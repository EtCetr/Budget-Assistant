import 'package:flutter_test/flutter_test.dart';
import 'package:budget_assistant/features/notifications/domain/models/notification_type.dart';
import 'package:budget_assistant/features/notifications/domain/usecases/generate_notification_usecase.dart';
import '../../../helpers/sqlite_probe.dart';
import '../../../helpers/test_db.dart';

/// Этап 24: отказ чтения ночного окна гасится — пуш не блокируется.
void main() {
  final skip = sqliteSkipReason();

  test('нет таблицы настроек — ночное окно считается выключенным', () async {
    final db = openTestDb();
    addTearDown(db.close);
    final seed = TestSeed(db);
    await seed.base();
    await db.customStatement('PRAGMA foreign_keys = OFF');
    await db.customStatement('DROP TABLE IF EXISTS app_settings');

    final created = await GenerateNotificationUseCase(db)(
      userId: kUserId,
      type: NotificationType.debtCreated,
      title: 'Заголовок',
      body: 'Текст',
    );

    expect(created, isTrue);
  }, skip: skip);
}