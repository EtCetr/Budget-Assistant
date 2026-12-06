import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';
import 'package:mocktail/mocktail.dart';
import 'package:budget_assistant/core/database/app_database.dart';
import 'package:budget_assistant/core/database/daos/notifications_dao.dart';
import 'package:budget_assistant/core/errors/failures.dart';
import 'package:budget_assistant/core/errors/result.dart';
import 'package:budget_assistant/features/budget/domain/entities/budget_limit.dart';
import 'package:budget_assistant/features/budget/domain/entities/effective_limit.dart';
import 'package:budget_assistant/features/budget/domain/entities/monthly_pnl.dart';
import 'package:budget_assistant/features/budget/domain/repositories/budget_limits_repository.dart';
import 'package:budget_assistant/features/budget/domain/usecases/check_budget_alerts_usecase.dart';
import 'package:budget_assistant/features/budget/domain/usecases/delete_budget_limit_usecase.dart';
import 'package:budget_assistant/features/budget/domain/usecases/get_effective_limit_usecase.dart';
import '../../../helpers/sqlite_probe.dart';
import '../../../helpers/test_db.dart';

class _MockRepo extends Mock implements BudgetLimitsRepository {}

/// Этап 24 (D24-143): onError-фолбэки и ветка алерта по остатку суммы.
/// Репозиторий ВОЗВРАЩАЕТ Error (не бросает) — иначе ветка fold не достигается.
BudgetLimit _limit({int amount = 100000, int percent = 80, int alertAmount = 0}) =>
    BudgetLimit(
      id: 'lim-1',
      userId: kUserId,
      spaceId: null,
      categoryId: 'c1',
      year: 2026,
      month: 7,
      limitAmount: amount,
      alertPercent: percent,
      alertAmount: alertAmount,
      createdAt: DateTime.utc(2026, 7, 1),
      updatedAt: DateTime.utc(2026, 7, 1),
    );

void main() {
  final skip = sqliteSkipReason();

  group('Ветки ошибок лимитов (in-memory)', () {
    late AppDatabase db;
    late TestSeed seed;
    late _MockRepo repo;
    late Logger logger;

    setUp(() async {
      db = openTestDb();
      seed = TestSeed(db);
      await seed.base();
      repo = _MockRepo();
      logger = Logger(level: Level.off);
      when(() => repo.getForMonth(
            userId: any(named: 'userId'),
            spaceId: any(named: 'spaceId'),
            year: any(named: 'year'),
            month: any(named: 'month'),
          )).thenAnswer((_) async => [_limit()]);
      when(() => repo.calculateMonthlyPnl(
            userId: any(named: 'userId'),
            spaceId: any(named: 'spaceId'),
            year: any(named: 'year'),
            month: any(named: 'month'),
            excludeLargeExpenses: any(named: 'excludeLargeExpenses'),
          )).thenAnswer((_) async => const Success(MonthlyPnl(
            year: 2026,
            month: 7,
            totalIncome: 0,
            totalExpense: 0,
            savingsRate: 0,
            transactionCount: 0,
          )));
      when(() => repo.calculateCategoryExpense(
            userId: any(named: 'userId'),
            spaceId: any(named: 'spaceId'),
            categoryId: any(named: 'categoryId'),
            year: any(named: 'year'),
            month: any(named: 'month'),
          )).thenAnswer((_) async => const Success(0));
    });

    tearDown(() async {
      await db.close();
    });

    Future<int> alertCount() async =>
        (await db.select(db.notifications).get()).length;

    CheckBudgetAlertsUseCase alerts() => CheckBudgetAlertsUseCase(
          repository: repo,
          notificationsDao: NotificationsDao(db),
          logger: logger,
        );

    Future<Result<void>> runAlerts({
      String mode = 'individual',
      int percent = 80,
      int amount = 0,
    }) =>
        alerts()(
          userId: kUserId,
          year: 2026,
          month: 7,
          alertMode: mode,
          globalAlertPercent: percent,
          globalAlertAmount: amount,
        );

    test('отказ P&L даёт нулевой расход и не создаёт глобальный алерт',
        () async {
      when(() => repo.calculateMonthlyPnl(
            userId: any(named: 'userId'),
            spaceId: any(named: 'spaceId'),
            year: any(named: 'year'),
            month: any(named: 'month'),
            excludeLargeExpenses: any(named: 'excludeLargeExpenses'),
          )).thenAnswer((_) async => const Error(Failure.database('pnl down')));

      final r = await runAlerts(mode: 'global_percent');

      expect(r, isA<Success<void>>());
      expect(await alertCount(), 0);
    });

    test('отказ расхода категории даёт ноль и алерт по остатку суммы',
        () async {
      when(() => repo.getForMonth(
            userId: any(named: 'userId'),
            spaceId: any(named: 'spaceId'),
            year: any(named: 'year'),
            month: any(named: 'month'),
          )).thenAnswer((_) async => [_limit(alertAmount: 100000)]);
      when(() => repo.calculateCategoryExpense(
            userId: any(named: 'userId'),
            spaceId: any(named: 'spaceId'),
            categoryId: any(named: 'categoryId'),
            year: any(named: 'year'),
            month: any(named: 'month'),
          )).thenAnswer((_) async => const Error(Failure.database('expense down')));

      final r = await runAlerts();

      expect(r, isA<Success<void>>());
      expect(await alertCount(), 1);
    });

    test('остаток меньше порога суммы — алерт с суммой в тексте', () async {
      when(() => repo.getForMonth(
            userId: any(named: 'userId'),
            spaceId: any(named: 'spaceId'),
            year: any(named: 'year'),
            month: any(named: 'month'),
          )).thenAnswer((_) async => [_limit(percent: 0, alertAmount: 15000)]);
      when(() => repo.calculateCategoryExpense(
            userId: any(named: 'userId'),
            spaceId: any(named: 'spaceId'),
            categoryId: any(named: 'categoryId'),
            year: any(named: 'year'),
            month: any(named: 'month'),
          )).thenAnswer((_) async => const Success(90000));

      await runAlerts();

      final rows = await db.select(db.notifications).get();
      expect(rows.length, 1);
      expect(rows.single.body, contains('150'));
      expect(rows.single.relatedEntityId, 'c1');
    });

    test('отказ чтения лимитов превращается в Error', () async {
      when(() => repo.getForMonth(
            userId: any(named: 'userId'),
            spaceId: any(named: 'spaceId'),
            year: any(named: 'year'),
            month: any(named: 'month'),
          )).thenThrow(Exception('db down'));

      expect(await runAlerts(), isA<Error<void>>());
    });

    test('эффективный лимит: отказ текущего расхода даёт ноль', () async {
      when(() => repo.getForCategory(
            userId: any(named: 'userId'),
            spaceId: any(named: 'spaceId'),
            categoryId: any(named: 'categoryId'),
            year: any(named: 'year'),
            month: any(named: 'month'),
          )).thenAnswer((_) async => _limit());
      when(() => repo.calculateCategoryExpense(
            userId: any(named: 'userId'),
            spaceId: any(named: 'spaceId'),
            categoryId: any(named: 'categoryId'),
            year: any(named: 'year'),
            month: any(named: 'month'),
          )).thenAnswer((_) async => const Error(Failure.database('down')));

      final r = await GetEffectiveLimitUseCase(repository: repo, logger: logger)(
        userId: kUserId,
        categoryId: 'c1',
        year: 2026,
        month: 7,
        inheritLimit: false,
        carryOverUnused: false,
      );

      expect((r as Success<EffectiveLimit>).value.spent, 0);
    });

    test('перенос остатка: отказ прошлого расхода переносит весь лимит',
        () async {
      when(() => repo.getForCategory(
            userId: kUserId,
            spaceId: null,
            categoryId: 'c1',
            year: 2026,
            month: 7,
          )).thenAnswer((_) async => null);
      when(() => repo.getForCategory(
            userId: kUserId,
            spaceId: null,
            categoryId: 'c1',
            year: 2026,
            month: 6,
          )).thenAnswer((_) async => _limit());
      when(() => repo.calculateCategoryExpense(
            userId: kUserId,
            spaceId: null,
            categoryId: 'c1',
            year: 2026,
            month: 7,
          )).thenAnswer((_) async => const Success(0));
      when(() => repo.calculateCategoryExpense(
            userId: kUserId,
            spaceId: null,
            categoryId: 'c1',
            year: 2026,
            month: 6,
          )).thenAnswer((_) async => const Error(Failure.database('down')));

      final r = await GetEffectiveLimitUseCase(repository: repo, logger: logger)(
        userId: kUserId,
        categoryId: 'c1',
        year: 2026,
        month: 7,
        inheritLimit: true,
        carryOverUnused: true,
      );

      expect((r as Success<EffectiveLimit>).value.carriedOver, 100000);
    });

    test('удаление лимита: отказ репозитория превращается в Error', () async {
      when(() => repo.delete(any())).thenThrow(Exception('db down'));

      final r = await DeleteBudgetLimitUseCase(repository: repo, logger: logger)('lim-1');

      expect(r, isA<Error<void>>());
    });
  }, skip: skip);
}