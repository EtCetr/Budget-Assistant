import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:budget_assistant/core/database/app_database.dart';
import 'package:budget_assistant/features/notifications/domain/models/notification_type.dart';
import 'package:budget_assistant/features/notifications/domain/usecases/notification_triggers_usecase.dart';
import '../../../helpers/sqlite_probe.dart';
import '../../../helpers/test_db.dart';

/// Этап 24: блок долгов в матрице триггеров (ТОМ 5 §2, ТЗ 6.3.13).
/// debtCreated / debtClosed / debtForgiven / debtOverdue.
///
/// Долги сидятся raw SQL по именам колонок из запроса UseCase.
/// created_by — NOT NULL без дефолта, обязателен при вставке.
void main() {
  final skip = sqliteSkipReason();

  group('Триггеры долгов (in-memory)', () {
    late AppDatabase db;
    late TestSeed seed;
    late NotificationTriggersUseCase useCase;

    final now = DateTime(2026, 7, 15, 12);

    int epoch(DateTime d) => d.millisecondsSinceEpoch ~/ 1000;

    Future<void> sql(String statement, List<Object?> args) =>
        db.customStatement(statement, args);

    Future<void> debt({
      required String id,
      String? creditorId,
      String? debtorId,
      int amount = 100000,
      String status = 'active',
      DateTime? due,
      DateTime? created,
      DateTime? updated,
    }) async {
      final old = now.subtract(const Duration(days: 30));
      await sql(
        'INSERT INTO debts (id, amount, currency, creditor_id, debtor_id, '
        'due_date, resolution_status, created_by, created_at, updated_at, '
        'sync_status) VALUES (?,?,?,?,?,?,?,?,?,?,?)',
        [
          id,
          amount,
          'RUB',
          creditorId,
          debtorId,
          due == null ? null : epoch(due),
          status,
          kUserId,
          epoch(created ?? now.subtract(const Duration(hours: 1))),
          epoch(updated ?? old),
          'pending',
        ],
      );
    }

    Future<List<NotificationTriggerResult>> run() =>
        useCase.evaluate(kUserId, now);

    List<NotificationType> typesOf(List<NotificationTriggerResult> r) =>
        r.map((e) => e.type).toList();

    setUp(() async {
      db = openTestDb();
      seed = TestSeed(db);
      await seed.base();
      await seed.user(kOtherUserId);
      await db.appSettingsDao.getForUser(kUserId);
      useCase = NotificationTriggersUseCase(db);
    });

    tearDown(() async {
      await db.close();
    });

    test('я должник: новый долг — «Вы должны»', () async {
      await debt(id: 'd1', creditorId: kOtherUserId, debtorId: kUserId);

      final hit = (await run())
          .firstWhere((e) => e.type == NotificationType.debtCreated);

      expect(hit.title, contains('Вы должны'));
      expect(hit.entityId, 'd1');
      expect(hit.dedupDays, 30);
    });

    test('я кредитор: новый долг — «Вам должны»', () async {
      await debt(id: 'd1', creditorId: kUserId, debtorId: kOtherUserId);

      final hit = (await run())
          .firstWhere((e) => e.type == NotificationType.debtCreated);

      expect(hit.title, contains('Вам должны'));
    });

    test('закрытый долг — пуш о закрытии', () async {
      await debt(
        id: 'd1',
        creditorId: kUserId,
        debtorId: kOtherUserId,
        status: 'resolved',
        created: now.subtract(const Duration(days: 30)),
        updated: now.subtract(const Duration(hours: 1)),
      );

      final types = typesOf(await run());
      expect(types, contains(NotificationType.debtClosed));
      expect(types, isNot(contains(NotificationType.debtCreated)));
    });

    test('прощённый долг пушится только должнику', () async {
      await debt(
        id: 'd1',
        creditorId: kOtherUserId,
        debtorId: kUserId,
        status: 'forgiven',
        created: now.subtract(const Duration(days: 30)),
        updated: now.subtract(const Duration(hours: 1)),
      );

      final hit = (await run())
          .firstWhere((e) => e.type == NotificationType.debtForgiven);
      expect(hit.body, contains('1 000'));
    });

    test('кредитор не получает пуш о прощении', () async {
      await debt(
        id: 'd1',
        creditorId: kUserId,
        debtorId: kOtherUserId,
        status: 'forgiven',
        created: now.subtract(const Duration(days: 30)),
        updated: now.subtract(const Duration(hours: 1)),
      );

      expect(
        typesOf(await run()),
        isNot(contains(NotificationType.debtForgiven)),
      );
    });

    test('просрочка на 10 дней — пуш с числом дней и дедупом 7', () async {
      await debt(
        id: 'd1',
        creditorId: kUserId,
        debtorId: kOtherUserId,
        due: now.subtract(const Duration(days: 10)),
        created: now.subtract(const Duration(days: 30)),
      );

      final hit = (await run())
          .firstWhere((e) => e.type == NotificationType.debtOverdue);
      expect(hit.title, contains('10'));
      expect(hit.dedupDays, 7);
    });

    test('глобальный тумблер долгов гасит весь блок', () async {
      await debt(id: 'd1', creditorId: kOtherUserId, debtorId: kUserId);
      await sql(
        'UPDATE app_settings SET enable_debt_alerts = 0 WHERE user_id = ?',
        [kUserId],
      );

      expect(
        typesOf(await run()),
        isNot(contains(NotificationType.debtCreated)),
      );
    });

    test('выключенный per-type тумблер гасит только свой тип (D24-78)',
        () async {
      await debt(
        id: 'd1',
        creditorId: kUserId,
        debtorId: kOtherUserId,
        due: now.subtract(const Duration(days: 10)),
      );
      await sql(
        'UPDATE app_settings SET notification_settings_json = ? '
        'WHERE user_id = ?',
        [jsonEncode({NotificationType.debtCreated.dbValue: false}), kUserId],
      );

      final types = typesOf(await run());
      expect(types, isNot(contains(NotificationType.debtCreated)));
      expect(types, contains(NotificationType.debtOverdue));
    });
  }, skip: skip);
}