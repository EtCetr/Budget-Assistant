import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';
import 'package:budget_assistant/core/database/app_database.dart';
import 'package:budget_assistant/features/receipts/data/datasources/product_analytics_cache_dao.dart';
import 'package:budget_assistant/features/receipts/data/repositories/product_analytics_cache_repository_impl.dart';
import 'package:budget_assistant/features/receipts/domain/entities/product_analytics_cache_entry.dart';
import '../../../helpers/sqlite_probe.dart';
import '../../../helpers/test_db.dart';

/// Этап 24: кэш аналитики товаров на реальной БД (ТЗ 6.3.24.12.2).
/// Пересчёт атомарный: DELETE + INSERT в одном batch (D20-5).
/// Личный скоуп хранится как space_id = '' (не NULL).
///
/// СКОУП: базовый фильтр — user_id = ?. Флаг includeFamily ДОБАВЛЯЕТ
/// OR-ветку по space_id, то есть строки ДРУГИХ участников пространства.
/// Свои семейные строки видны всегда, независимо от флага.
ProductAnalyticsCacheEntry _entry({
  required String id,
  String userId = kUserId,
  String spaceId = '',
  required String day,
  String hash = 'abcdef1234567890',
  int purchases = 1,
  int spend = 10000,
  double qty = 1,
  int avg = 10000,
  String? categoryId,
  DateTime? updatedAt,
}) =>
    ProductAnalyticsCacheEntry(
      id: id,
      userId: userId,
      spaceId: spaceId,
      day: day,
      productHash: hash,
      categoryId: categoryId,
      purchases: purchases,
      totalSpendKopecks: spend,
      totalQuantity: qty,
      avgPriceKopecks: avg,
      updatedAt: updatedAt ?? DateTime.utc(2026, 7, 15),
    );

void main() {
  final skip = sqliteSkipReason();

  group('ProductAnalyticsCacheRepositoryImpl (in-memory)', () {
    late AppDatabase db;
    late TestSeed seed;
    late ProductAnalyticsCacheRepositoryImpl repo;

    setUp(() async {
      db = openTestDb();
      seed = TestSeed(db);
      await seed.base();
      repo = ProductAnalyticsCacheRepositoryImpl(
        dao: ProductAnalyticsCacheDao(db),
        logger: Logger(level: Level.off),
      );
    });

    tearDown(() async {
      await db.close();
    });

    Future<int> rowCount() async =>
        (await db.select(db.productAnalyticsCache).get()).length;

    test('пересчёт записывает агрегаты', () async {
      await repo.replaceAllForUser(kUserId, [
        _entry(id: 'a1', day: '2026-07-01'),
        _entry(id: 'a2', day: '2026-07-02'),
      ]);

      final rows = await repo.forPeriod(userId: kUserId);
      expect(rows.length, 2);
      expect(rows.first.totalSpendKopecks, 10000);
    });

    test('повторный пересчёт заменяет строки без дублей', () async {
      await repo.replaceAllForUser(kUserId, [
        _entry(id: 'a1', day: '2026-07-01'),
        _entry(id: 'a2', day: '2026-07-02'),
      ]);

      await repo.replaceAllForUser(kUserId, [
        _entry(id: 'b1', day: '2026-07-03', spend: 5000),
      ]);

      expect(await rowCount(), 1);
      final rows = await repo.forPeriod(userId: kUserId);
      expect(rows.single.id, 'b1');
      expect(rows.single.totalSpendKopecks, 5000);
    });

    test('пустой список очищает кэш пользователя', () async {
      await repo.replaceAllForUser(kUserId, [
        _entry(id: 'a1', day: '2026-07-01'),
      ]);

      await repo.replaceAllForUser(kUserId, const []);

      expect(await rowCount(), 0);
    });

    test('чужой пользователь не затрагивается пересчётом', () async {
      await seed.user(kOtherUserId);
      await repo.replaceAllForUser(kOtherUserId, [
        _entry(id: 'other', userId: kOtherUserId, day: '2026-07-01'),
      ]);

      await repo.replaceAllForUser(kUserId, const []);

      expect(await rowCount(), 1);
      expect(await repo.forPeriod(userId: kUserId), isEmpty);
    });

    test('границы периода включительны', () async {
      await repo.replaceAllForUser(kUserId, [
        _entry(id: 'a1', day: '2026-07-01'),
        _entry(id: 'a2', day: '2026-07-15'),
        _entry(id: 'a3', day: '2026-07-31'),
      ]);

      final rows = await repo.forPeriod(
        userId: kUserId,
        fromDay: '2026-07-01',
        toDay: '2026-07-31',
      );

      expect(rows.length, 3);
    });

    test('строки вне периода исключаются', () async {
      await repo.replaceAllForUser(kUserId, [
        _entry(id: 'before', day: '2026-06-30'),
        _entry(id: 'in', day: '2026-07-15'),
        _entry(id: 'after', day: '2026-08-01'),
      ]);

      final rows = await repo.forPeriod(
        userId: kUserId,
        fromDay: '2026-07-01',
        toDay: '2026-07-31',
      );

      expect(rows.map((r) => r.id).toList(), ['in']);
    });

    test('без includeFamily чужие строки не берутся', () async {
      await seed.user(kOtherUserId);
      await repo.replaceAllForUser(kUserId, [
        _entry(id: 'mine', day: '2026-07-01'),
      ]);
      await repo.replaceAllForUser(kOtherUserId, [
        _entry(
          id: 'other',
          userId: kOtherUserId,
          day: '2026-07-02',
          spaceId: kSpaceId,
        ),
      ]);

      final rows = await repo.forPeriod(userId: kUserId);

      expect(rows.map((r) => r.id).toList(), ['mine']);
    });

    test('свои семейные строки видны и без includeFamily', () async {
      await repo.replaceAllForUser(kUserId, [
        _entry(id: 'mine', day: '2026-07-01'),
        _entry(id: 'my-family', day: '2026-07-02', spaceId: kSpaceId),
      ]);

      final rows = await repo.forPeriod(userId: kUserId);

      expect(rows.map((r) => r.id).toSet(), {'mine', 'my-family'});
    });

    test('includeFamily добавляет строки других участников пространства',
        () async {
      await seed.user(kOtherUserId);
      await repo.replaceAllForUser(kUserId, [
        _entry(id: 'mine', day: '2026-07-01'),
      ]);
      await repo.replaceAllForUser(kOtherUserId, [
        _entry(
          id: 'family',
          userId: kOtherUserId,
          day: '2026-07-02',
          spaceId: kSpaceId,
        ),
      ]);

      final rows = await repo.forPeriod(
        userId: kUserId,
        familySpaceId: kSpaceId,
        includeFamily: true,
      );

      expect(rows.map((r) => r.id).toSet(), {'mine', 'family'});
    });

    test('includeFamily без familySpaceId ничего не добавляет', () async {
      await seed.user(kOtherUserId);
      await repo.replaceAllForUser(kUserId, [
        _entry(id: 'mine', day: '2026-07-01'),
      ]);
      await repo.replaceAllForUser(kOtherUserId, [
        _entry(
          id: 'other',
          userId: kOtherUserId,
          day: '2026-07-02',
          spaceId: kSpaceId,
        ),
      ]);

      final rows = await repo.forPeriod(userId: kUserId, includeFamily: true);

      expect(rows.map((r) => r.id).toList(), ['mine']);
    });

    test('чужое пространство не подмешивается', () async {
      await seed.user(kOtherUserId);
      await seed.space('s2');
      await repo.replaceAllForUser(kUserId, [
        _entry(id: 'mine', day: '2026-07-01'),
      ]);
      await repo.replaceAllForUser(kOtherUserId, [
        _entry(
          id: 'foreign',
          userId: kOtherUserId,
          day: '2026-07-02',
          spaceId: 's2',
        ),
      ]);

      final rows = await repo.forPeriod(
        userId: kUserId,
        familySpaceId: kSpaceId,
        includeFamily: true,
      );

      expect(rows.map((r) => r.id).toList(), ['mine']);
    });

    test('строки отсортированы по дню', () async {
      await repo.replaceAllForUser(kUserId, [
        _entry(id: 'a3', day: '2026-07-20'),
        _entry(id: 'a1', day: '2026-07-01'),
        _entry(id: 'a2', day: '2026-07-10'),
      ]);

      final rows = await repo.forPeriod(userId: kUserId);

      expect(
        rows.map((r) => r.day).toList(),
        ['2026-07-01', '2026-07-10', '2026-07-20'],
      );
    });

    test('lastUpdatedAt: максимум по строкам, пусто — null', () async {
      expect(await repo.lastUpdatedAt(kUserId), isNull);

      await repo.replaceAllForUser(kUserId, [
        _entry(
          id: 'a1',
          day: '2026-07-01',
          updatedAt: DateTime.utc(2026, 7, 10),
        ),
        _entry(
          id: 'a2',
          day: '2026-07-02',
          updatedAt: DateTime.utc(2026, 7, 20),
        ),
      ]);

      final last = await repo.lastUpdatedAt(kUserId);
      expect(last, isNotNull);
      expect(
        last!.toUtc().isAtSameMomentAs(DateTime.utc(2026, 7, 20)),
        isTrue,
      );
    });
  }, skip: skip);
}