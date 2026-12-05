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

/// Этап 24: оставшиеся ветки пересчёта годовых итогов —
/// конвертация по курсу, вывод с инвест-счёта, завершённые цели, кэшбэк.
void main() {
  final skip = sqliteSkipReason();

  group('RecalculateYearlyAggregates: курс, инвестиции, цели, кэшбэк', () {
    late Directory dir;
    late AppDatabase db;
    late TestSeed seed;
    late FakeYearlyAggregatesRepository repo;
    late RecalculateYearlyAggregatesUseCase useCase;

    final day = DateTime.utc(2026, 7, 15, 12);

    setUp(() async {
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
      dir = installFakePaths();
      db = AppDatabase.forTesting(
        NativeDatabase(File(p.join(dir.path, 'budget_assistant.sqlite'))),
      );
      seed = TestSeed(db);
      await seed.base();
      repo = FakeYearlyAggregatesRepository();
      useCase = RecalculateYearlyAggregatesUseCase(
        repository: repo,
        logger: Logger(level: Level.off),
      );
    });

    tearDown(() async {
      try {
        await db.close();
      } catch (_) {}
      removeFakePaths(dir);
    });

    int epoch(DateTime d) => d.millisecondsSinceEpoch ~/ 1000;

    Future<void> sql(String s, List<Object?> a) => db.customStatement(s, a);

    Future<void> tx({
      required String id,
      required int amount,
      TransactionType type = TransactionType.expense,
      String? categoryId = 'c1',
      String? currency,
      String accountId = kAccountId,
      String? linkedAccountId,
    }) =>
        seed.tx(
          id: id,
          amountKopecks: amount,
          type: type,
          categoryId: categoryId,
          accountId: accountId,
          linkedAccountId: linkedAccountId,
          date: day,
        );

    Future<void> investAccount() async {
      await db.into(db.accounts).insert(AccountsCompanion.insert(
            id: 'inv',
            userId: kUserId,
            bankName: 'Брокер',
            customName: 'Инвест',
            accountType: 'investment_broker',
            currency: 'RUB',
            currentBalance: 0,
            createdAt: day,
            updatedAt: day,
          ));
    }

    Future<void> cashback({
      required String id,
      String? categoryId,
      required String categoryName,
      int bps = 500,
      DateTime? expires,
    }) =>
        sql(
          'INSERT INTO cashback_matrix (id, account_id, category_id, '
          'category_name, percent_bps, status, lifetime_type, expires_at, '
          'created_at, updated_at, sync_status) VALUES (?,?,?,?,?,?,?,?,?,?,?)',
          [
            id,
            kAccountId,
            categoryId,
            categoryName,
            bps,
            'approved',
            'monthly',
            epoch(expires ?? DateTime.utc(2026, 12, 31)),
            epoch(DateTime.utc(2026, 1, 1)),
            epoch(DateTime.utc(2026, 1, 1)),
            'pending',
          ],
        );

    Future<dynamic> run() async {
      await db.close();
      return useCase(userId: kUserId, year: 2026, baseCurrency: 'RUB');
    }

    test('валютная операция конвертируется по курсу на дату', () async {
      await sql(
        'INSERT INTO exchange_rates (id, from_currency, to_currency, date, '
        'rate, source, created_at) VALUES (?,?,?,?,?,?,?)',
        [
          'r1',
          'USD',
          'RUB',
          epoch(DateTime.utc(2026, 7, 1)),
          90.0,
          'cbr',
          epoch(DateTime.utc(2026, 7, 1)),
        ],
      );
      await db.into(db.transactions).insert(TransactionsCompanion.insert(
            id: 'usd',
            accountId: kAccountId,
            userId: kUserId,
            date: day,
            amount: 10000,
            type: TransactionType.expense,
            originalCurrency: const Value('USD'),
            customCategoryId: const Value('c1'),
            createdAt: day,
            updatedAt: day,
          ));

      final data = await run();

      expect(data!.totalExpense, 900000);
      expect(data.hasStaleRates, isFalse);
    });

    test('вывод с инвест-счёта уменьшает нетто-вложения', () async {
      await investAccount();
      await tx(
        id: 'out',
        amount: 150000,
        type: TransactionType.transfer,
        accountId: 'inv',
        linkedAccountId: kAccountId,
        categoryId: null,
      );

      final data = await run();

      expect(data!.netInvested, -150000);
    });

    test('цель завершённая в отчётном году считается достигнутой', () async {
      await db.into(db.savingsGoals).insert(SavingsGoalsCompanion(
            id: const Value('g1'),
            userId: const Value(kUserId),
            name: const Value('Отпуск'),
            targetAmount: const Value(100000),
            currentAmount: const Value(100000),
            status: const Value('completed'),
            isArchived: const Value(false),
            completedAt: Value(DateTime.utc(2026, 6, 1)),
            createdAt: Value(DateTime.utc(2026, 1, 1)),
            updatedAt: Value(DateTime.utc(2026, 6, 1)),
          ));

      final data = await run();

      expect(data!.goalsTotal, 1);
      expect(data.goalsCompleted, 1);
    });

    test('кэшбэк по category_id считается от NET-трат', () async {
      await tx(id: 'e1', amount: 100000);
      await cashback(id: 'cb1', categoryId: 'c1', categoryName: 'Продукты');

      final data = await run();

      expect(data!.cashbackTotal, 5000);
      expect(data.cashbackBestCategory, 'Продукты');
      expect(data.cashbackTop.length, 1);
      expect(data.cashbackTop.first.amount, 5000);
    });

    test('кэшбэк без category_id находит категорию по имени', () async {
      await tx(id: 'e1', amount: 100000);
      await cashback(id: 'cb1', categoryId: null, categoryName: 'Продукты');

      final data = await run();

      expect(data!.cashbackTotal, 5000);
      expect(data.cashbackBestCategory, 'Продукты');
    });

    test('истёкший до года кэшбэк не считается', () async {
      await tx(id: 'e1', amount: 100000);
      await cashback(
        id: 'cb1',
        categoryId: 'c1',
        categoryName: 'Продукты',
        expires: DateTime.utc(2025, 12, 31),
      );

      final data = await run();

      expect(data!.cashbackTotal, 0);
      expect(data.cashbackTop, isEmpty);
    });
  }, skip: skip);
}