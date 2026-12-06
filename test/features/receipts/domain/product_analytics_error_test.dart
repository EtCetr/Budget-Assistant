import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';
import 'package:uuid/uuid.dart';
import 'package:budget_assistant/core/database/app_database.dart';
import 'package:budget_assistant/core/errors/result.dart';
import 'package:budget_assistant/features/receipts/data/datasources/product_analytics_cache_dao.dart';
import 'package:budget_assistant/features/receipts/data/datasources/product_analytics_source_dao.dart';
import 'package:budget_assistant/features/receipts/data/repositories/product_analytics_cache_repository_impl.dart';
import 'package:budget_assistant/features/receipts/domain/usecases/calculate_price_trend_usecase.dart';
import 'package:budget_assistant/features/receipts/domain/usecases/get_product_details_usecase.dart';
import 'package:budget_assistant/features/receipts/domain/usecases/recalculate_product_analytics_cache_usecase.dart';
import '../../../helpers/sqlite_probe.dart';
import '../../../helpers/test_db.dart';

/// Этап 24: отказ источника в аналитике товаров превращается в Error.
/// Отказ инъектируется DROP TABLE receipts (D24-112).
void main() {
  final skip = sqliteSkipReason();

  group('Ошибки аналитики товаров (in-memory)', () {
    late AppDatabase db;
    late TestSeed seed;
    late Logger logger;

    setUp(() async {
      db = openTestDb();
      seed = TestSeed(db);
      await seed.base();
      logger = Logger(level: Level.off);
      await db.customStatement('PRAGMA foreign_keys = OFF');
      await db.customStatement('DROP TABLE IF EXISTS receipts');
    });

    tearDown(() async {
      await db.close();
    });

    test('детализация товара: отказ БД -> Error', () async {
      final useCase = GetProductDetailsUseCase(
        sourceDao: ProductAnalyticsSourceDao(db),
        trendUseCase: CalculatePriceTrendUseCase(logger: logger),
        logger: logger,
      );

      final r = await useCase(
        userId: kUserId,
        productHash: 'abcdef1234567890',
        namesByHash: const <String, String>{},
      );

      expect(r, isA<Error<Object?>>());
    });

    test('пересчёт кэша: отказ БД -> Error', () async {
      final useCase = RecalculateProductAnalyticsCacheUseCase(
        sourceDao: ProductAnalyticsSourceDao(db),
        cacheRepo: ProductAnalyticsCacheRepositoryImpl(
          dao: ProductAnalyticsCacheDao(db),
          logger: logger,
        ),
        uuid: const Uuid(),
        logger: logger,
      );

      expect(await useCase(userId: kUserId), isA<Error<int>>());
    });
  }, skip: skip);
}