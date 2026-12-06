import 'package:flutter_test/flutter_test.dart';
import 'package:budget_assistant/core/database/app_database.dart';
import 'package:budget_assistant/features/notifications/domain/models/notification_type.dart';
import 'package:budget_assistant/features/notifications/domain/usecases/generate_notification_usecase.dart';
import 'package:budget_assistant/features/notifications/domain/usecases/notification_triggers_usecase.dart';
import '../../../helpers/sqlite_probe.dart';
import '../../../helpers/test_db.dart';

/// Этап 24 (D24-133/D24-135): остаток catch матрицы триггеров и
/// ночное окно через полночь.
String _hhmm(DateTime d) =>
    '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

void main() {
  final skip = sqliteSkipReason();

  group('Остаток веток уведомлений (in-memory)', () {
    late AppDatabase db;
    late TestSeed seed;

    setUp(() async {
      db = openTestDb();
      seed = TestSeed(db);
      await seed.base();
      await db.appSettingsDao.getForUser(kUserId);
    });

    tearDown(() async {
      await db.close();
    });

    Future<void> drop(String table) async {
      await db.customStatement('PRAGMA foreign_keys = OFF');
      await db.customStatement('DROP TABLE IF EXISTS $table');
    }

    Future<void> membership() async {
      await db.into(db.memberships).insert(MembershipsCompanion.insert(
            id: 'm1',
            userId: kUserId,
            spaceId: kSpaceId,
            joinedAt: DateTime.utc(2026, 1, 1),
          ));
      await db.customStatement(
        'UPDATE spaces SET monthly_budget_limit = ? WHERE id = ?',
        [1000000, kSpaceId],
      );
    }

    test('отказ таблицы операций гасит лимиты и подарки', () async {
      await membership();
      await drop('transactions');

      final types = (await NotificationTriggersUseCase(db)
              .evaluate(kUserId, DateTime(2026, 7, 15, 12)))
          .map((e) => e.type)
          .toList();

      expect(types, isNot(contains(NotificationType.limitGlobalPercent)));
      expect(types, isNot(contains(NotificationType.giftPurchaseAlert)));
    });

    test('отказ таблицы пользователей гасит активность группы', () async {
      await membership();
      await drop('users');

      final types = (await NotificationTriggersUseCase(db)
              .evaluate(kUserId, DateTime(2026, 7, 15, 12)))
          .map((e) => e.type)
          .toList();

      expect(types, isNot(contains(NotificationType.adminHeartbeatWarning)));
      expect(types, isNot(contains(NotificationType.memberActivity)));
    });

    test('ночное окно через полночь вне окна не блокирует пуш', () async {
      final now = DateTime.now();
      await db.customStatement(
        'UPDATE app_settings SET night_mode_enabled = 1, '
        'night_mode_start = ?, night_mode_end = ? WHERE user_id = ?',
        [
          _hhmm(now.add(const Duration(hours: 1))),
          _hhmm(now.subtract(const Duration(hours: 1))),
          kUserId,
        ],
      );

      final created = await GenerateNotificationUseCase(db)(
        userId: kUserId,
        type: NotificationType.debtCreated,
        title: 'Заголовок',
        body: 'Текст',
      );

      expect(created, isTrue);
    });
  }, skip: skip);
}