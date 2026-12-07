import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';
import 'package:budget_assistant/core/database/app_database.dart' hide Account;
import 'package:budget_assistant/core/utils/result.dart';
import 'package:budget_assistant/features/accounts/domain/entities/account_types.dart';
import 'package:budget_assistant/features/accounts/domain/usecases/calculate_net_worth_usecase.dart';
import '../../../helpers/fake_account_repository.dart';
import '../../../helpers/sqlite_probe.dart';
import '../../../helpers/test_db.dart';

/// Этап 24: Net Worth = активы − обязательства + капитал по ипотеке
/// + виртуальные копилки (ТОМ 4 §5.2). Деньги — целые копейки.
///
/// Этап 24.9: архивные счета исключены (D24-169), виртуальные копилки
/// добавляются (D24-168). Тесты без db не читают копилки.
void main() {
  final skip = sqliteSkipReason();

  late FakeAccountRepository repo;
  late CalculateNetWorthUseCase useCase;

  setUp(() {
    repo = FakeAccountRepository();
    useCase = CalculateNetWorthUseCase(
      repository: repo,
      logger: Logger(level: Level.off),
    );
  });

  Future<int> netWorth() async {
    final result = await useCase.execute('u1');
    expect(result.isSuccess, isTrue, reason: 'Ожидался успех: $result');
    return result.value;
  }

  test('нет счетов — Net Worth равен нулю', () async {
    expect(await netWorth(), 0);
  });

  test('обычные счета складываются', () async {
    repo.accounts['a'] = makeAccount(id: 'a', balance: 100000);
    repo.accounts['b'] =
        makeAccount(id: 'b', type: AccountTypes.cash, balance: 50000);
    repo.accounts['c'] =
        makeAccount(id: 'c', type: AccountTypes.savings, balance: 200000);
    expect(await netWorth(), 350000);
  });

  test('ипотека учитывается как капитал: стоимость минус остаток долга',
      () async {
    repo.accounts['a'] = makeAccount(id: 'a', balance: 100000);
    repo.accounts['m'] = makeAccount(
      id: 'm',
      type: AccountTypes.mortgage,
      balance: 300000000,
    );
    repo.mortgages['m'] =
        makeMortgage(accountId: 'm', propertyValue: 800000000);
    expect(await netWorth(), 500100000);
  });

  test('ипотека без записи mortgages не влияет на Net Worth', () async {
    repo.accounts['a'] = makeAccount(id: 'a', balance: 100000);
    repo.accounts['m'] = makeAccount(
      id: 'm',
      type: AccountTypes.mortgage,
      balance: 300000000,
    );
    expect(await netWorth(), 100000);
  });

  test('кредит (loan) вычитается из Net Worth', () async {
    repo.accounts['a'] = makeAccount(id: 'a', balance: 100000);
    repo.accounts['l'] = makeAccount(id: 'l', type: 'loan', balance: 500000);
    expect(await netWorth(), -400000);
  });

  test('кредитка с отрицательным балансом уменьшает Net Worth', () async {
    repo.accounts['a'] = makeAccount(id: 'a', balance: 100000);
    repo.accounts['c'] = makeAccount(
      id: 'c',
      type: AccountTypes.credit,
      balance: -200000,
    );
    expect(await netWorth(), -100000);
  });

  test('архивные счета исключены, системные учитываются (D24-169)', () async {
    repo.accounts['arch'] =
        makeAccount(id: 'arch', balance: 50000, isArchived: true);
    repo.accounts['sys'] =
        makeAccount(id: 'sys', balance: 30000, isSystem: true);
    expect(await netWorth(), 30000);
  });

  test('архивная ипотека не даёт капитал', () async {
    repo.accounts['m'] = makeAccount(
      id: 'm',
      type: AccountTypes.mortgage,
      balance: 300000000,
      isArchived: true,
    );
    repo.mortgages['m'] =
        makeMortgage(accountId: 'm', propertyValue: 800000000);
    expect(await netWorth(), 0);
  });

  test('чужие счета не попадают в расчёт', () async {
    repo.accounts['mine'] = makeAccount(id: 'mine', balance: 100000);
    repo.accounts['other'] =
        makeAccount(id: 'other', userId: 'u2', balance: 999999);
    expect(await netWorth(), 100000);
  });

  test('ошибка репозитория возвращается как FailureResult', () async {
    repo.error = Exception('db down');
    final result = await useCase.execute('u1');
    expect(result.isFailure, isTrue);
    expect(result, isA<FailureResult<int>>());
  });

  group('Mortgage.calculateNetWorthContribution', () {
    test('положительный капитал', () {
      final m = makeMortgage(accountId: 'm', propertyValue: 800000000);
      expect(m.calculateNetWorthContribution(300000000), 500000000);
    });

    test('отрицательный капитал, когда долг больше стоимости', () {
      final m = makeMortgage(accountId: 'm', propertyValue: 300000000);
      expect(m.calculateNetWorthContribution(500000000), -200000000);
    });
  });

  group('Виртуальные копилки (in-memory, D24-168)', () {
    late AppDatabase db;
    late TestSeed seed;
    late CalculateNetWorthUseCase withDb;

    setUp(() async {
      db = openTestDb();
      seed = TestSeed(db);
      await seed.base();
      repo = FakeAccountRepository();
      repo.accounts['a'] =
          makeAccount(id: 'a', userId: kUserId, balance: 100000);
      withDb = CalculateNetWorthUseCase(
        repository: repo,
        logger: Logger(level: Level.off),
        db: db,
      );
    });

    tearDown(() async {
      await db.close();
    });

    Future<void> goal({
      required String id,
      required int current,
      String? linkedAccountId,
      bool isArchived = false,
    }) =>
        db.into(db.savingsGoals).insert(SavingsGoalsCompanion(
              id: Value(id),
              userId: const Value(kUserId),
              name: Value('Цель $id'),
              targetAmount: const Value(10000000),
              currentAmount: Value(current),
              linkedAccountId: Value(linkedAccountId),
              status: const Value('active'),
              isArchived: Value(isArchived),
              createdAt: Value(DateTime.utc(2026, 1, 1)),
              updatedAt: Value(DateTime.utc(2026, 7, 1)),
            ));

    Future<int> run() async {
      final r = await withDb.execute(kUserId);
      expect(r.isSuccess, isTrue, reason: '$r');
      return r.value;
    }

    test('виртуальная копилка добавляется к капиталу', () async {
      await goal(id: 'g1', current: 500000);
      expect(await run(), 600000);
    });

    test('привязанная копилка не удваивает деньги счёта', () async {
      await goal(id: 'g1', current: 500000, linkedAccountId: kAccountId);
      expect(await run(), 100000);
    });

    test('архивная копилка не считается', () async {
      await goal(id: 'g1', current: 500000, isArchived: true);
      expect(await run(), 100000);
    });
  }, skip: skip);
}