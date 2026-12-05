import 'package:flutter_test/flutter_test.dart';
import 'package:budget_assistant/core/database/app_database.dart';
import 'package:budget_assistant/features/notifications/domain/models/notification_type.dart';
import 'package:budget_assistant/features/notifications/domain/usecases/generate_daily_digest_usecase.dart';
import 'package:budget_assistant/features/notifications/domain/usecases/generate_notification_usecase.dart';
import 'package:budget_assistant/features/notifications/domain/usecases/handle_notification_action_usecase.dart';
import '../../../helpers/sqlite_probe.dart';
import '../../../helpers/test_db.dart';

/// Этап 24: ветки ошибок уведомлений.
/// Генерация и обработка действий пробрасывают отказ,
/// markAsRead и дайджест гасят его (пуш не должен ронять приложение).
void main() {
  final skip = sqliteSkipReason();

  group('Ошибки уведомлений (in-memory)', () {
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

    test('генерация пуша: отказ БД пробрасывается', () async {
      await drop('notifications');

      await expectLater(
        GenerateNotificationUseCase(db)(
          userId: kUserId,
          type: NotificationType.debtCreated,
          title: 'Заголовок',
          body: 'Текст',
        ),
        throwsA(isA<Object>()),
      );
    });

    test('обработка действия: отказ БД пробрасывается', () async {
      await drop('notifications');

      await expectLater(
        HandleNotificationActionUseCase(db)(
          notificationId: 'n1',
          action: 'confirmed',
        ),
        throwsA(isA<Object>()),
      );
    });

    test('markAsRead гасит отказ БД', () async {
      await drop('notifications');

      await HandleNotificationActionUseCase(db).markAsRead('n1');
    });

    test('дайджест при отказе чтения настроек возвращает null', () async {
      await drop('app_settings');

      expect(
        await GenerateDailyDigestUseCase(db)
            .maybeGenerate(kUserId, DateTime(2026, 7, 15, 20)),
        isNull,
      );
    });
  }, skip: skip);
}