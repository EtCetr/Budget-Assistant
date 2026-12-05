import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:budget_assistant/core/database/app_database.dart';
import 'package:budget_assistant/features/notifications/domain/models/notification_type.dart';
import 'package:budget_assistant/features/notifications/domain/usecases/notification_triggers_usecase.dart';
import '../../../helpers/sqlite_probe.dart';
import '../../../helpers/test_db.dart';

/// Этап 24: изоляция блоков матрицы триггеров (ТОМ 5 §2).
/// Каждый блок обёрнут в свой try/catch: отказ одного источника
/// не должен ломать остальные пуши.
///
/// Отказ инъектируется DROP TABLE (с PRAGMA foreign_keys = OFF,
/// прецедент DeleteAccountUseCase) — точно по нужному блоку.
void main() {
  final skip = sqliteSkipReason();

  group('Изоляция ошибок триггеров (in-memory)', () {
    late AppDatabase db;
    late TestSeed seed;
    late NotificationTriggersUseCase useCase;

    final now = DateTime(2026, 7, 15, 12);

    setUp(() async {
      db = openTestDb();
      seed = TestSeed(db);
      await seed.base();
      await db.appSettingsDao.getForUser(kUserId);
      useCase = NotificationTriggersUseCase(db);
    });

    tearDown(() async {
      await db.close();
    });

    Future<void> dropTable(String name) async {
      await db.customStatement('PRAGMA foreign_keys = OFF');
      await db.customStatement('DROP TABLE IF EXISTS $name');
    }

    Future<void> addReminder() async {
      await db.into(db.reminders).insert(RemindersCompanion(
            id: const Value('r1'),
            userId: const Value(kUserId),
            title: const Value('Оплатить интернет'),
            remindAt: Value(now.add(const Duration(hours: 2))),
            createdAt: Value(now.toUtc()),
            updatedAt: Value(now.toUtc()),
          ));
    }

    Future<List<NotificationType>> typesAt([DateTime? at]) async {
      final r = await useCase.evaluate(kUserId, at ?? now);
      return r.map((e) => e.type).toList();
    }

    test('отказ чтения настроек — используются дефолты, без исключения',
        () async {
      await dropTable('app_settings');

      expect(await typesAt(), isA<List<NotificationType>>());
    });

    test('отказ списка пространств — глобальные лимиты пропущены', () async {
      await dropTable('memberships');

      expect(
        await typesAt(),
        isNot(contains(NotificationType.limitGlobalPercent)),
      );
    });

    test('отказ лимитов категорий — блок пропущен', () async {
      await dropTable('budget_limits');

      expect(
        await typesAt(),
        isNot(contains(NotificationType.limitIndividual)),
      );
    });

    test('отказ кэша прогноза — дефицит пропущен', () async {
      await dropTable('forecast_cache');

      expect(
        await typesAt(),
        isNot(contains(NotificationType.deficitForecastWarning)),
      );
    });

    test('отказ таблицы долгов — блок долгов пропущен', () async {
      await dropTable('debts');

      final types = await typesAt();
      expect(types, isNot(contains(NotificationType.debtCreated)));
      expect(types, isNot(contains(NotificationType.debtOverdue)));
    });

    test('отказ напоминаний — блок пропущен', () async {
      await dropTable('reminders');

      expect(
        await typesAt(),
        isNot(contains(NotificationType.reminderDue)),
      );
    });

    test('отказ регулярных платежей — подписки пропущены', () async {
      await dropTable('recurring_transactions');

      expect(
        await typesAt(),
        isNot(contains(NotificationType.recurringDetected)),
      );
    });

    test('отказ праздников — режим секретности пропущен', () async {
      await dropTable('holidays');

      expect(
        await typesAt(),
        isNot(contains(NotificationType.holidaySecrecyStart)),
      );
    });

    test('отказ целей — вехи и дедлайны пропущены', () async {
      await dropTable('savings_goals');

      final types = await typesAt();
      expect(types, isNot(contains(NotificationType.goalMilestone)));
      expect(types, isNot(contains(NotificationType.goalDeadlineApproaching)));
    });

    test('отказ конфликтов синка — блок пропущен', () async {
      await dropTable('sync_conflicts');

      expect(
        await typesAt(),
        isNot(contains(NotificationType.syncConflictManual)),
      );
    });

    test('отказ чеков — непривязанные чеки пропущены', () async {
      await dropTable('receipts');

      expect(
        await typesAt(),
        isNot(contains(NotificationType.unmatchedReceipt)),
      );
    });

    test('отказ импорта — напоминание о выписке пропущено', () async {
      await dropTable('import_drafts');

      expect(
        await typesAt(DateTime(2026, 7, 25, 12)),
        isNot(contains(NotificationType.bankStatementReminder)),
      );
    });

    test('отказ годовых итогов — пуш отчёта пропущен', () async {
      await dropTable('yearly_aggregates');

      expect(
        await typesAt(DateTime(2026, 12, 27, 12)),
        isNot(contains(NotificationType.yearReviewReady)),
      );
    });

    test('падение одного блока не мешает другому', () async {
      await addReminder();
      await dropTable('debts');
      await dropTable('savings_goals');

      final types = await typesAt();

      expect(types, contains(NotificationType.reminderDue));
      expect(types, isNot(contains(NotificationType.debtCreated)));
    });
  }, skip: skip);
}