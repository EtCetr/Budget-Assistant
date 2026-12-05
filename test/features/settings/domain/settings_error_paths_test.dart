import 'package:flutter_test/flutter_test.dart';
import 'package:budget_assistant/core/database/app_database.dart';
import 'package:budget_assistant/features/settings/domain/usecases/clear_local_cache_usecase.dart';
import 'package:budget_assistant/features/settings/domain/usecases/export_all_data_usecase.dart';
import 'package:budget_assistant/features/settings/domain/usecases/update_app_settings_usecase.dart';
import '../../../helpers/sqlite_probe.dart';
import '../../../helpers/test_db.dart';

/// Этап 24: ветки ошибок настроек. Отказ источника инъектируется
/// DROP TABLE (PRAGMA foreign_keys = OFF — прецедент DeleteAccountUseCase).
void main() {
  final skip = sqliteSkipReason();

  group('Ошибки настроек (in-memory)', () {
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

    test('очистка кэша: отказ БД пробрасывается', () async {
      await drop('forecast_cache');

      await expectLater(
        ClearLocalCacheUseCase(db: db)(),
        throwsA(isA<Object>()),
      );
    });

    test('обновление настроек: отказ БД пробрасывается', () async {
      await drop('app_settings');

      await expectLater(
        UpdateAppSettingsUseCase(db: db)(
          userId: kUserId,
          changes: const AppSettingsCompanion(),
        ),
        throwsA(isA<Object>()),
      );
    });

    test('экспорт всех данных: отказ чтения пробрасывается', () async {
      await drop('transactions');

      await expectLater(
        ExportAllDataUseCase(db: db)(),
        throwsA(isA<Object>()),
      );
    });
  }, skip: skip);
}