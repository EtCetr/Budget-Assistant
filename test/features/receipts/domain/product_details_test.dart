import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';
import 'package:budget_assistant/core/database/app_database.dart';
import 'package:budget_assistant/core/errors/result.dart';
import 'package:budget_assistant/features/receipts/data/datasources/product_analytics_source_dao.dart';
import 'package:budget_assistant/features/receipts/domain/entities/product_analytics_models.dart';
import 'package:budget_assistant/features/receipts/domain/services/product_hash_util.dart';
import 'package:budget_assistant/features/receipts/domain/usecases/calculate_price_trend_usecase.dart';
import 'package:budget_assistant/features/receipts/domain/usecases/get_product_details_usecase.dart';
import '../../../helpers/sqlite_probe.dart';
import '../../../helpers/test_db.dart';

/// Этап 24: детализация товара (ТЗ 6.3.24.6) из сырых чеков.
/// Мин/макс/средняя по дням, волатильность (stddev), разбивка по магазинам.
/// Кэш не хранит магазины, поэтому источник — receipts + receipt_items.
void main() {
  final skip = sqliteSkipReason();

  group('GetProductDetailsUseCase (in-memory)', () {
    late AppDatabase db;
    late TestSeed seed;
    late GetProductDetailsUseCase useCase;

    final milkHash = ProductHashUtil.hash('молоко');

    setUp(() async {
      db = openTestDb();
      seed = TestSeed(db);
      await seed.base();
      final logger = Logger(level: Level.off);
      useCase = GetProductDetailsUseCase(
        sourceDao: ProductAnalyticsSourceDao(db),
        trendUseCase: CalculatePriceTrendUseCase(logger: logger),
        logger: logger,
      );
    });

    tearDown(() async {
      await db.close();
    });

    Future<void> receipt({
      required String id,
      String store = 'Пятёрочка',
      String status = 'confirmed',
      required DateTime date,
    }) async {
      await db.into(db.receipts).insert(ReceiptsCompanion(
            id: Value(id),
            userId: const Value(kUserId),
            storeName: Value(store),
            totalAmount: const Value(10000),
            receiptDate: Value(date),
            status: Value(status),
            currency: const Value('RUB'),
            createdAt: Value(date),
            updatedAt: Value(date),
            syncStatus: const Value('pending'),
          ));
    }

    Future<void> item({
      required String id,
      required String receiptId,
      String? normalized = 'молоко',
      int total = 10000,
      double qty = 1,
      bool excluded = false,
    }) async {
      final d = DateTime(2026, 7, 15, 12);
      await db.into(db.receiptItems).insert(ReceiptItemsCompanion(
            id: Value(id),
            receiptId: Value(receiptId),
            originalName: const Value('Молоко'),
            normalizedName: Value(normalized),
            quantity: Value(qty),
            unitPrice: Value(total),
            totalPrice: Value(total),
            isExcluded: Value(excluded),
            createdAt: Value(d),
            updatedAt: Value(d),
            syncStatus: const Value('pending'),
          ));
    }

    Future<ProductDetails?> run({Map<String, String> names = const {}}) async {
      final r = await useCase(
        userId: kUserId,
        productHash: milkHash,
        namesByHash: names,
      );
      return (r as Success<ProductDetails?>).value;
    }

    test('нет покупок товара — null', () async {
      expect(await run(), isNull);
    });

    test('мин, макс и средняя цена по дням', () async {
      await receipt(id: 'r1', date: DateTime(2026, 7, 1, 12));
      await receipt(id: 'r2', date: DateTime(2026, 7, 10, 12));
      await item(id: 'i1', receiptId: 'r1', total: 10000);
      await item(id: 'i2', receiptId: 'r2', total: 20000);

      final d = await run();

      expect(d!.minPriceKopecks, 10000);
      expect(d.minDay, '2026-07-01');
      expect(d.maxPriceKopecks, 20000);
      expect(d.maxDay, '2026-07-10');
      expect(d.avgPriceKopecks, 15000);
      expect(d.totalSpendKopecks, 30000);
      expect(d.points.length, 2);
    });

    test('волатильность двух цен 100 и 200 рублей = 5000 копеек', () async {
      await receipt(id: 'r1', date: DateTime(2026, 7, 1, 12));
      await receipt(id: 'r2', date: DateTime(2026, 7, 10, 12));
      await item(id: 'i1', receiptId: 'r1', total: 10000);
      await item(id: 'i2', receiptId: 'r2', total: 20000);

      expect((await run())!.volatilityKopecks, closeTo(5000, 0.001));
    });

    test('одинаковая цена даёт нулевую волатильность', () async {
      await receipt(id: 'r1', date: DateTime(2026, 7, 1, 12));
      await receipt(id: 'r2', date: DateTime(2026, 7, 10, 12));
      await item(id: 'i1', receiptId: 'r1');
      await item(id: 'i2', receiptId: 'r2');

      expect((await run())!.volatilityKopecks, 0);
    });

    test('магазины отсортированы по числу покупок', () async {
      await receipt(id: 'a1', store: 'Лента', date: DateTime(2026, 7, 1, 12));
      await receipt(id: 'a2', store: 'Лента', date: DateTime(2026, 7, 2, 12));
      await receipt(id: 'b1', store: 'Магнит', date: DateTime(2026, 7, 3, 12));
      await item(id: 'i1', receiptId: 'a1');
      await item(id: 'i2', receiptId: 'a2');
      await item(id: 'i3', receiptId: 'b1');

      final stores = (await run())!.stores;

      expect(stores.length, 2);
      expect(stores.first.storeName, 'Лента');
      expect(stores.first.purchases, 2);
      expect(stores.last.purchases, 1);
    });

    test('покупки считаются по уникальным чекам, а не по позициям', () async {
      await receipt(id: 'r1', date: DateTime(2026, 7, 1, 12));
      await item(id: 'i1', receiptId: 'r1');
      await item(id: 'i2', receiptId: 'r1');

      final d = await run();

      expect(d!.purchases, 1);
      expect(d.totalSpendKopecks, 20000);
    });

    test('черновик чека не попадает в детализацию', () async {
      await receipt(
        id: 'r1',
        status: 'draft',
        date: DateTime(2026, 7, 1, 12),
      );
      await item(id: 'i1', receiptId: 'r1');

      expect(await run(), isNull);
    });

    test('исключённые и ненормализованные позиции пропускаются', () async {
      await receipt(id: 'r1', date: DateTime(2026, 7, 1, 12));
      await item(id: 'i1', receiptId: 'r1', excluded: true);
      await item(id: 'i2', receiptId: 'r1', normalized: null);

      expect(await run(), isNull);
    });

    test('другой товар не попадает в детализацию', () async {
      await receipt(id: 'r1', date: DateTime(2026, 7, 1, 12));
      await item(id: 'i1', receiptId: 'r1', normalized: 'хлеб');

      expect(await run(), isNull);
    });

    test('имя берётся из карты, иначе первые 8 символов хэша', () async {
      await receipt(id: 'r1', date: DateTime(2026, 7, 1, 12));
      await item(id: 'i1', receiptId: 'r1');

      final named = await run(names: {milkHash: 'Молоко 3.2%'});
      final unnamed = await run();

      expect(named!.name, 'Молоко 3.2%');
      expect(unnamed!.name, milkHash.substring(0, 8));
    });

    test('категория резолвится по алиасу товара', () async {
      await receipt(id: 'r1', date: DateTime(2026, 7, 1, 12));
      await item(id: 'i1', receiptId: 'r1');
      await db.into(db.productAliases).insert(ProductAliasesCompanion(
            id: const Value('al1'),
            userId: const Value(kUserId),
            originalNameHash: Value(milkHash),
            normalizedName: const Value('молоко'),
            categoryId: const Value('c2'),
            usageCount: const Value(1),
            createdAt: Value(DateTime(2026, 7, 1)),
            updatedAt: Value(DateTime(2026, 7, 1)),
            syncStatus: const Value('pending'),
          ));

      expect((await run())!.categoryId, 'c2');
    });

    test('тренд считается по ценовому ряду', () async {
      await receipt(id: 'r1', date: DateTime(2026, 7, 1, 12));
      await receipt(id: 'r2', date: DateTime(2026, 7, 2, 12));
      await receipt(id: 'r3', date: DateTime(2026, 7, 3, 12));
      await item(id: 'i1', receiptId: 'r1', total: 10000);
      await item(id: 'i2', receiptId: 'r2', total: 11000);
      await item(id: 'i3', receiptId: 'r3', total: 12000);

      expect((await run())!.trend, PriceTrend.rising);
    });
  }, skip: skip);
}