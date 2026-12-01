import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';
import 'package:uuid/uuid.dart';
import 'package:budget_assistant/core/database/app_database.dart';
import 'package:budget_assistant/core/errors/result.dart';
import 'package:budget_assistant/features/receipts/data/datasources/product_analytics_cache_dao.dart';
import 'package:budget_assistant/features/receipts/data/datasources/product_analytics_source_dao.dart';
import 'package:budget_assistant/features/receipts/data/repositories/product_analytics_cache_repository_impl.dart';
import 'package:budget_assistant/features/receipts/domain/services/product_hash_util.dart';
import 'package:budget_assistant/features/receipts/domain/usecases/recalculate_product_analytics_cache_usecase.dart';
import '../../../helpers/sqlite_probe.dart';
import '../../../helpers/test_db.dart';

/// Этап 24: пересчёт кэша аналитики товаров (ТЗ 6.3.24.12.2).
/// Группировка по (space, локальный день, product_hash);
/// draft-чеки, исключённые и ненормализованные позиции не учитываются.
void main() {
  final skip = sqliteSkipReason();

  group('RecalculateProductAnalyticsCacheUseCase (in-memory)', () {
    late AppDatabase db;
    late TestSeed seed;
    late ProductAnalyticsCacheRepositoryImpl cacheRepo;
    late RecalculateProductAnalyticsCacheUseCase useCase;

    final day = DateTime(2026, 7, 15, 12);
    final milkHash = ProductHashUtil.hash('молоко');

    setUp(() async {
      db = openTestDb();
      seed = TestSeed(db);
      await seed.base();
      cacheRepo = ProductAnalyticsCacheRepositoryImpl(
        dao: ProductAnalyticsCacheDao(db),
        logger: Logger(level: Level.off),
      );
      useCase = RecalculateProductAnalyticsCacheUseCase(
        sourceDao: ProductAnalyticsSourceDao(db),
        cacheRepo: cacheRepo,
        uuid: const Uuid(),
        logger: Logger(level: Level.off),
      );
    });

    tearDown(() async {
      await db.close();
    });

    Future<void> receipt({
      required String id,
      String store = 'Пятёрочка',
      String status = 'confirmed',
      String? spaceId,
      DateTime? date,
    }) async {
      final d = date ?? day;
      await db.into(db.receipts).insert(ReceiptsCompanion(
            id: Value(id),
            userId: const Value(kUserId),
            spaceId: Value(spaceId),
            storeName: Value(store),
            totalAmount: const Value(10000),
            receiptDate: Value(d),
            status: Value(status),
            currency: const Value('RUB'),
            createdAt: Value(d),
            updatedAt: Value(d),
            syncStatus: const Value('pending'),
          ));
    }

    Future<void> item({
      required String id,
      required String receiptId,
      String? normalized = 'молоко',
      int total = 10000,
      double qty = 1,
      String? categoryId,
      bool excluded = false,
    }) async {
      await db.into(db.receiptItems).insert(ReceiptItemsCompanion(
            id: Value(id),
            receiptId: Value(receiptId),
            originalName: const Value('Молоко'),
            normalizedName: Value(normalized),
            quantity: Value(qty),
            unitPrice: Value(total),
            totalPrice: Value(total),
            categoryId: Value(categoryId),
            isExcluded: Value(excluded),
            createdAt: Value(day),
            updatedAt: Value(day),
            syncStatus: const Value('pending'),
          ));
    }

    Future<void> alias({String categoryId = 'c2'}) async {
      await db.into(db.productAliases).insert(ProductAliasesCompanion(
            id: const Value('al1'),
            userId: const Value(kUserId),
            originalNameHash: Value(milkHash),
            normalizedName: const Value('молоко'),
            categoryId: Value(categoryId),
            usageCount: const Value(1),
            createdAt: Value(day),
            updatedAt: Value(day),
            syncStatus: const Value('pending'),
          ));
    }

    Future<int> run() async {
      final r = await useCase(userId: kUserId);
      return (r as Success<int>).value;
    }

    test('нет чеков — ноль строк и пустой кэш', () async {
      expect(await run(), 0);
      expect(await cacheRepo.forPeriod(userId: kUserId), isEmpty);
    });

    test('только черновики — кэш очищается', () async {
      await receipt(id: 'r1', status: 'draft');
      await item(id: 'i1', receiptId: 'r1');

      expect(await run(), 0);
      expect(await cacheRepo.forPeriod(userId: kUserId), isEmpty);
    });

    test('подтверждённый чек даёт агрегат с суммой и средней ценой', () async {
      await receipt(id: 'r1');
      await item(id: 'i1', receiptId: 'r1', total: 30000, qty: 2);

      expect(await run(), 1);
      final row = (await cacheRepo.forPeriod(userId: kUserId)).single;
      expect(row.productHash, milkHash);
      expect(row.day, '2026-07-15');
      expect(row.purchases, 1);
      expect(row.totalSpendKopecks, 30000);
      expect(row.totalQuantity, 2);
      expect(row.avgPriceKopecks, 15000);
    });

    test('исключённая позиция не учитывается', () async {
      await receipt(id: 'r1');
      await item(id: 'i1', receiptId: 'r1', excluded: true);

      expect(await run(), 0);
    });

    test('позиция без нормализованного имени не учитывается', () async {
      await receipt(id: 'r1');
      await item(id: 'i1', receiptId: 'r1', normalized: null);
      await item(id: 'i2', receiptId: 'r1', normalized: '   ');

      expect(await run(), 0);
    });

    test('две позиции одного товара в чеке — одна покупка, суммы сложены',
        () async {
      await receipt(id: 'r1');
      await item(id: 'i1', receiptId: 'r1', total: 10000);
      await item(id: 'i2', receiptId: 'r1', total: 20000);

      await run();
      final row = (await cacheRepo.forPeriod(userId: kUserId)).single;
      expect(row.purchases, 1);
      expect(row.totalSpendKopecks, 30000);
    });

    test('два чека одного товара в один день — две покупки', () async {
      await receipt(id: 'r1');
      await receipt(id: 'r2', store: 'Лента');
      await item(id: 'i1', receiptId: 'r1');
      await item(id: 'i2', receiptId: 'r2');

      await run();
      final row = (await cacheRepo.forPeriod(userId: kUserId)).single;
      expect(row.purchases, 2);
      expect(row.totalSpendKopecks, 20000);
    });

    test('разные дни дают отдельные строки', () async {
      await receipt(id: 'r1', date: DateTime(2026, 7, 15, 12));
      await receipt(id: 'r2', date: DateTime(2026, 7, 16, 12));
      await item(id: 'i1', receiptId: 'r1');
      await item(id: 'i2', receiptId: 'r2');

      expect(await run(), 2);
    });

    test('категория из алиаса приоритетнее категории позиции', () async {
      await receipt(id: 'r1');
      await item(id: 'i1', receiptId: 'r1', categoryId: 'c1');
      await alias(categoryId: 'c2');

      await run();
      final row = (await cacheRepo.forPeriod(userId: kUserId)).single;
      expect(row.categoryId, 'c2');
    });

    test('без алиаса берётся категория позиции', () async {
      await receipt(id: 'r1');
      await item(id: 'i1', receiptId: 'r1', categoryId: 'c1');

      await run();
      expect(
        (await cacheRepo.forPeriod(userId: kUserId)).single.categoryId,
        'c1',
      );
    });

    test('личный чек пишется со пустым скоупом, семейный — с id группы',
        () async {
      await receipt(id: 'r1');
      await receipt(id: 'r2', spaceId: kSpaceId);
      await item(id: 'i1', receiptId: 'r1');
      await item(id: 'i2', receiptId: 'r2');

      expect(await run(), 2);
      final rows = await cacheRepo.forPeriod(
        userId: kUserId,
        familySpaceId: kSpaceId,
        includeFamily: true,
      );
      expect(rows.map((r) => r.spaceId).toSet(), {'', kSpaceId});
    });

    test('повторный пересчёт идемпотентен', () async {
      await receipt(id: 'r1');
      await item(id: 'i1', receiptId: 'r1');

      await run();
      await run();

      expect((await cacheRepo.forPeriod(userId: kUserId)).length, 1);
    });
  }, skip: skip);
}