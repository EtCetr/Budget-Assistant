import 'dart:io';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';
import 'package:path/path.dart' as p;
import 'package:budget_assistant/core/database/app_database.dart';
import 'package:budget_assistant/core/enums/transaction_enums.dart';
import 'package:budget_assistant/features/year_in_review/domain/usecases/recalculate_yearly_aggregates_usecase.dart';
import '../../../helpers/fake_path_provider.dart';
import '../../../helpers/fake_yearly_aggregates_repository.dart';
import '../../../helpers/sqlite_probe.dart';
import '../../../helpers/test_db.dart';

/// Этап 24: фоновый пересчёт годовых итогов (ТЗ 6.3.37.4).
/// UseCase открывает ФАЙЛОВУЮ БД в compute-изоляте, поэтому тест:
///   1) подменяет path_provider временным каталогом (D24-107),
///   2) создаёт и сидит budget_assistant.sqlite в этом каталоге,
///   3) закрывает соединение — изолят открывает своё.
///
/// Даты фикстур — полдень UTC середины месяца: локальный сдвиг
/// не может перенести операцию в другой месяц или год.
void main() {
  final skip = sqliteSkipReason();

  group('RecalculateYearlyAggregatesUseCase (файловая БД + isolate)', () {
    late Directory dir;
    late AppDatabase fileDb;
    late TestSeed seed;
    late FakeYearlyAggregatesRepository repo;
    late RecalculateYearlyAggregatesUseCase useCase;

    final y2026 = DateTime.utc(2026, 7, 15, 12);
    final y2025 = DateTime.utc(2025, 7, 15, 12);

    setUp(() async {
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
      dir = installFakePaths();
      fileDb = AppDatabase.forTesting(
        NativeDatabase(File(p.join(dir.path, 'budget_assistant.sqlite'))),
      );
      seed = TestSeed(fileDb);
      await seed.base();
      repo = FakeYearlyAggregatesRepository();
      useCase = RecalculateYearlyAggregatesUseCase(
        repository: repo,
        logger: Logger(level: Level.off),
      );
    });

    tearDown(() async {
      try {
        await fileDb.close();
      } catch (_) {}
      removeFakePaths(dir);
    });

    Future<void> addTx({
      required String id,
      required int amount,
      TransactionType type = TransactionType.expense,
      DateTime? date,
      String? categoryId = 'c1',
      String? merchant,
      String? currency,
      bool isSplit = false,
      bool isWithdrawal = false,
      String? goalId,
      AuditStatus audit = AuditStatus.verified,
      bool hidden = false,
      String? spaceId,
      String accountId = kAccountId,
      String? linkedAccountId,
    }) async {
      final d = date ?? y2026;
      await fileDb.into(fileDb.transactions).insert(
            TransactionsCompanion.insert(
              id: id,
              accountId: accountId,
              userId: kUserId,
              date: d,
              amount: amount,
              type: type,
              spaceId: Value(spaceId),
              linkedAccountId: Value(linkedAccountId),
              customCategoryId: Value(categoryId),
              merchantName: Value(merchant),
              originalCurrency: Value(currency),
              isSplit: Value(isSplit),
              isWithdrawal: Value(isWithdrawal),
              savingsGoalId: Value(goalId),
              auditStatus: Value(audit),
              isHiddenByCalendar: Value(hidden),
              createdAt: d,
              updatedAt: d,
            ),
          );
    }

    /// Закрывает соединение сида: дальше работает изолят.
    Future<void> seal() => fileDb.close();

    Future<dynamic> run({String? spaceId, int year = 2026}) =>
        useCase(
          userId: kUserId,
          year: year,
          baseCurrency: 'RUB',
          spaceId: spaceId,
        );

    test('пустой год: нули и записанный кэш', () async {
      await seal();

      final data = await run();

      expect(data!.transactionCount, 0);
      expect(data.totalExpense, 0);
      expect(data.totalIncome, 0);
      expect(data.year, 2026);
      expect(repo.upserts.length, 1);
      expect(repo.upserts.single.year, 2026);
    });

    test('доход и расход года, норма сбережений', () async {
      await addTx(
        id: 'inc',
        amount: 200000,
        type: TransactionType.income,
        categoryId: 'i1',
      );
      await addTx(id: 'exp', amount: 50000);
      await seal();

      final data = await run();

      expect(data!.totalIncome, 200000);
      expect(data.totalExpense, 50000);
      expect(data.savingsRate, 75);
      expect(data.transactionCount, 2);
    });

    test('рост дохода считается относительно прошлого года', () async {
      await addTx(
        id: 'prev',
        amount: 100000,
        type: TransactionType.income,
        categoryId: 'i1',
        date: y2025,
      );
      await addTx(
        id: 'cur',
        amount: 200000,
        type: TransactionType.income,
        categoryId: 'i1',
      );
      await seal();

      final data = await run();

      expect(data!.totalIncome, 200000);
      expect(data.incomeGrowthPercent, 100);
    });

    test('сплит: родитель исключён, суммы берутся из позиций', () async {
      await addTx(id: 'parent', amount: 100000, isSplit: true);
      await seed.split(
        id: 's1',
        transactionId: 'parent',
        categoryId: 'c1',
        amountKopecks: 60000,
      );
      await seed.split(
        id: 's2',
        transactionId: 'parent',
        categoryId: 'c2',
        amountKopecks: 40000,
      );
      await seal();

      final data = await run();

      expect(data!.totalExpense, 100000);
      expect(data.topCategories.length, 2);
      expect(data.topCategories.first.name, 'Продукты');
      expect(data.topCategories.first.percent, 60);
    });

    test('пополнение копилки идёт в накопления, а не в траты', () async {
      await fileDb.into(fileDb.savingsGoals).insert(SavingsGoalsCompanion(
            id: const Value('g1'),
            userId: const Value(kUserId),
            name: const Value('Отпуск'),
            targetAmount: const Value(1000000),
            currentAmount: const Value(30000),
            status: const Value('active'),
            isArchived: const Value(false),
            createdAt: Value(y2026),
            updatedAt: Value(y2026),
          ));
      await addTx(id: 'goal', amount: 30000, goalId: 'g1');
      await seal();

      final data = await run();

      expect(data!.totalSaved, 30000);
      expect(data.totalExpense, 0);
    });

    test('ignored-операция не попадает в итоги', () async {
      await addTx(id: 'ok', amount: 10000);
      await addTx(id: 'skip', amount: 90000, audit: AuditStatus.ignored);
      await seal();

      final data = await run();

      expect(data!.totalExpense, 10000);
      expect(data.transactionCount, 1);
    });

    test('семейный скоуп: секретные траты только общей строкой', () async {
      await addTx(id: 'open', amount: 20000, spaceId: kSpaceId);
      await addTx(
        id: 'secret',
        amount: 70000,
        spaceId: kSpaceId,
        hidden: true,
      );
      await seal();

      final data = await run(spaceId: kSpaceId);

      expect(data!.isFamily, isTrue);
      expect(data.totalExpense, 20000);
      expect(data.familySecretTotal, 70000);
      expect(data.familyMyPercent, 100);
    });

    test('подписки: траты по мерчантам активных регулярных платежей',
        () async {
      await fileDb.into(fileDb.recurringTransactions).insert(
            RecurringTransactionsCompanion(
              id: const Value('rec1'),
              userId: const Value(kUserId),
              merchantName: const Value('NETFLIX.COM'),
              merchantNameNormalized: const Value('netflix com'),
              averageAmount: const Value(99900),
              averageAmountBucket: const Value(100000),
              averageDayOfMonth: const Value(15),
              status: const Value('active'),
              createdAt: Value(y2026),
              updatedAt: Value(y2026),
            ),
          );
      await addTx(id: 'sub', amount: 99900, merchant: 'netflix.com');
      await addTx(id: 'other', amount: 5000, merchant: 'Пятёрочка');
      await seal();

      final data = await run();

      expect(data!.subscriptionsTotal, 99900);
      expect(data.subscriptionsMostExpensive, 'netflix.com');
    });

    test('операция в валюте без курса помечает отчёт как неточный',
        () async {
      await addTx(id: 'usd', amount: 10000, currency: 'USD');
      await seal();

      final data = await run();

      expect(data!.hasStaleRates, isTrue);
      expect(data.totalExpense, 10000);
    });

    test('перевод на инвест-счёт даёт нетто-вложения', () async {
      final now = DateTime.utc(2026, 1, 1);
      await fileDb.into(fileDb.accounts).insert(AccountsCompanion.insert(
            id: 'inv',
            userId: kUserId,
            bankName: 'Брокер',
            customName: 'Инвест',
            accountType: 'investment_broker',
            currency: 'RUB',
            currentBalance: 0,
            createdAt: now,
            updatedAt: now,
          ));
      await addTx(
        id: 'to-inv',
        amount: 150000,
        type: TransactionType.transfer,
        linkedAccountId: 'inv',
        categoryId: null,
      );
      await seal();

      final data = await run();

      expect(data!.netInvested, 150000);
      expect(data.totalExpense, 0);
    });

    test('щедрый месяц и день определяются по максимуму трат', () async {
      await addTx(id: 'jul', amount: 10000, date: DateTime.utc(2026, 7, 10, 12));
      await addTx(id: 'aug', amount: 90000, date: DateTime.utc(2026, 8, 20, 12));
      await seal();

      final data = await run();

      expect(data!.mostGenerousMonth, 8);
      expect(data.mostGenerousDayAmount, 90000);
      expect(data.mostGenerousDay, isNotNull);
      expect(data.firstBudgetMonth, 7);
    });
  }, skip: skip);
}