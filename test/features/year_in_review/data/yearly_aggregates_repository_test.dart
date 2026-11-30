import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';
import 'package:budget_assistant/core/database/app_database.dart';
import 'package:budget_assistant/features/year_in_review/data/datasources/yearly_aggregates_dao.dart';
import 'package:budget_assistant/features/year_in_review/data/repositories/yearly_aggregates_repository_impl.dart';
import '../../../helpers/sqlite_probe.dart';
import '../../../helpers/test_db.dart';

/// Этап 24: YearlyAggregatesRepositoryImpl на реальной БД (ТЗ 6.3.37.16).
/// Скоуп: space_id IS NULL = личная статистика, иначе семейная.
/// Кэш живёт по (user_id, space_id, year) — одна строка на скоуп и год.
void main() {
  final skip = sqliteSkipReason();

  group('YearlyAggregatesRepositoryImpl (in-memory)', () {
    late AppDatabase db;
    late TestSeed seed;
    late YearlyAggregatesRepositoryImpl repo;

    setUp(() async {
      db = openTestDb();
      seed = TestSeed(db);
      await seed.base();
      repo = YearlyAggregatesRepositoryImpl(
        dao: YearlyAggregatesDao(db),
        logger: Logger(level: Level.off),
      );
    });

    tearDown(() async {
      await db.close();
    });

    test('upsert создаёт строку, getForScope её возвращает', () async {
      await repo.upsert(
        userId: kUserId,
        spaceId: null,
        year: 2026,
        dataJson: '{"transactionCount":5}',
      );

      final row = await repo.getForScope(
        userId: kUserId,
        spaceId: null,
        year: 2026,
      );

      expect(row, isNotNull);
      expect(row!.year, 2026);
      expect(row.spaceId, isNull);
      expect(row.dataJson, contains('"transactionCount":5'));
      expect(row.isViewed, isFalse);
    });

    test('повторный upsert обновляет данные того же скоупа', () async {
      await repo.upsert(
        userId: kUserId,
        spaceId: null,
        year: 2026,
        dataJson: '{"transactionCount":5}',
      );
      await repo.upsert(
        userId: kUserId,
        spaceId: null,
        year: 2026,
        dataJson: '{"transactionCount":9}',
      );

      final row = await repo.getForScope(
        userId: kUserId,
        spaceId: null,
        year: 2026,
      );
      expect(row!.dataJson, contains('"transactionCount":9'));
      expect((await db.select(db.yearlyAggregates).get()).length, 1);
    });

    test('markViewed ставит флаг просмотра', () async {
      await repo.upsert(
        userId: kUserId,
        spaceId: null,
        year: 2026,
        dataJson: '{}',
      );

      await repo.markViewed(userId: kUserId, spaceId: null, year: 2026);

      final row = await repo.getForScope(
        userId: kUserId,
        spaceId: null,
        year: 2026,
      );
      expect(row!.isViewed, isTrue);
    });

    test('личный и семейный скоуп — независимые строки', () async {
      await repo.upsert(
        userId: kUserId,
        spaceId: null,
        year: 2026,
        dataJson: '{"scope":"personal"}',
      );
      await repo.upsert(
        userId: kUserId,
        spaceId: kSpaceId,
        year: 2026,
        dataJson: '{"scope":"family"}',
      );

      final personal = await repo.getForScope(
        userId: kUserId,
        spaceId: null,
        year: 2026,
      );
      final family = await repo.getForScope(
        userId: kUserId,
        spaceId: kSpaceId,
        year: 2026,
      );

      expect(personal!.dataJson, contains('personal'));
      expect(family!.dataJson, contains('family'));
      expect((await db.select(db.yearlyAggregates).get()).length, 2);
    });

    test('отсутствующий кэш — null', () async {
      expect(
        await repo.getForScope(userId: kUserId, spaceId: null, year: 2020),
        isNull,
      );
    });

    test('availableYears: без операций список пуст', () async {
      expect(await repo.availableYears(userId: kUserId), isEmpty);
    });

    test('availableYears: годы по убыванию с числом операций и флагами',
        () async {
      await seed.tx(
        id: 't25',
        amountKopecks: 1000,
        categoryId: 'c1',
        date: DateTime(2025, 5, 10, 12),
      );
      await seed.tx(
        id: 't26a',
        amountKopecks: 2000,
        categoryId: 'c1',
        date: DateTime(2026, 7, 15, 12),
      );
      await seed.tx(
        id: 't26b',
        amountKopecks: 3000,
        categoryId: 'c1',
        date: DateTime(2026, 8, 15, 12),
      );
      await repo.upsert(
        userId: kUserId,
        spaceId: null,
        year: 2026,
        dataJson: '{}',
      );
      await repo.markViewed(userId: kUserId, spaceId: null, year: 2026);

      final years = await repo.availableYears(userId: kUserId);

      expect(years.map((y) => y.year).toList(), [2026, 2025]);
      expect(years.first.transactionCount, 2);
      expect(years.first.isCalculated, isTrue);
      expect(years.first.isViewed, isTrue);
      expect(years.last.transactionCount, 1);
      expect(years.last.isCalculated, isFalse);
      expect(years.last.isViewed, isFalse);
    });

    test('lastTransactionUpdate: null без операций, значение при наличии',
        () async {
      expect(
        await repo.lastTransactionUpdate(userId: kUserId, spaceId: null),
        isNull,
      );

      await seed.tx(
        id: 't1',
        amountKopecks: 1000,
        categoryId: 'c1',
        date: DateTime(2026, 7, 15, 12),
      );

      expect(
        await repo.lastTransactionUpdate(userId: kUserId, spaceId: null),
        isNotNull,
      );
    });
  }, skip: skip);
}