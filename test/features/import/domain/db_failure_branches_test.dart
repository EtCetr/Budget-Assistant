import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';
import 'package:budget_assistant/core/database/app_database.dart';
import 'package:budget_assistant/features/import/domain/usecases/auto_categorize_usecase.dart';
import 'package:budget_assistant/features/receipts/domain/usecases/product_aliases_settings_usecases.dart';
import '../../../helpers/sqlite_probe.dart';
import '../../../helpers/test_db.dart';

/// Этап 24: отказы БД в автокатегоризации гасятся (подсказки нет),
/// в настройках алиасов — пробрасываются.
void main() {
  final skip = sqliteSkipReason();

  group('Отказы БД (in-memory)', () {
    late AppDatabase db;
    late TestSeed seed;
    late Logger logger;

    setUp(() async {
      db = openTestDb();
      seed = TestSeed(db);
      await seed.base();
      logger = Logger(level: Level.off);
    });

    tearDown(() async {
      await db.close();
    });

    Future<void> drop(String table) async {
      await db.customStatement('PRAGMA foreign_keys = OFF');
      await db.customStatement('DROP TABLE IF EXISTS $table');
    }

    test('нет таблицы правил и банковского маппинга — подсказки нет', () async {
      await drop('category_rules');

      final r = await AutoCategorizeUseCase(db: db, logger: logger).suggestFor(
        merchantName: 'Пятёрочка',
        bankCategory: 'Подарки',
        userId: kUserId,
      );

      expect(r, isNull);
    });

    test('нет таблицы операций — история не считается', () async {
      await drop('transactions');

      final r = await AutoCategorizeUseCase(db: db, logger: logger).suggestFor(
        merchantName: 'Пятёрочка',
        userId: kUserId,
      );

      expect(r, isNull);
    });

    test('правка алиаса при отказе БД пробрасывается', () async {
      await drop('product_aliases');

      await expectLater(
        UpdateProductAliasUseCase(db: db)(
          id: 'a1',
          normalizedName: 'молоко',
          categoryId: 'c1',
        ),
        throwsA(isA<Object>()),
      );
    });

    test('удаление алиаса при отказе БД пробрасывается', () async {
      await drop('product_aliases');

      await expectLater(
        DeleteProductAliasUseCase(db: db)('a1'),
        throwsA(isA<Object>()),
      );
    });
  }, skip: skip);
}