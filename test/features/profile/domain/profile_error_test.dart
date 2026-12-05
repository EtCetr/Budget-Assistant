import 'package:flutter_test/flutter_test.dart';
import 'package:budget_assistant/features/profile/domain/usecases/update_profile_usecase.dart';
import '../../../helpers/sqlite_probe.dart';
import '../../../helpers/test_db.dart';

/// Этап 24: ветка ошибки обновления профиля.
void main() {
  final skip = sqliteSkipReason();

  test('отказ БД при правке профиля пробрасывается', () async {
    final db = openTestDb();
    addTearDown(db.close);
    final seed = TestSeed(db);
    await seed.user(kUserId);
    await db.customStatement('PRAGMA foreign_keys = OFF');
    await db.customStatement('DROP TABLE IF EXISTS users');

    await expectLater(
      UpdateProfileUseCase(db: db)(
        userId: kUserId,
        displayName: 'Иван',
        displayNameDative: 'Ивану',
      ),
      throwsA(isA<Object>()),
    );
  }, skip: skip);
}