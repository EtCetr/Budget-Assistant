import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:budget_assistant/core/database/app_database.dart';
import 'package:budget_assistant/features/receipts/data/datasources/receipt_items_dao.dart';
import 'package:budget_assistant/features/receipts/data/datasources/receipts_dao.dart';
import '../../../helpers/sqlite_probe.dart';
import '../../../helpers/test_db.dart';

/// Этап 24: DAO чеков и позиций (Этап 16, ТЗ 6.3.22–6.3.23).
/// Тонкий слой над Drift: сортировки, статусы, каскады по receipt_id.
void main() {
  final skip = sqliteSkipReason();

  group('ReceiptsDao / ReceiptItemsDao (in-memory)', () {
    late AppDatabase db;
    late TestSeed seed;
    late ReceiptsDao receipts;
    late ReceiptItemsDao items;

    setUp(() async {
      db = openTestDb();
      seed = TestSeed(db);
      await seed.base();
      receipts = ReceiptsDao(db);
      items = ReceiptItemsDao(db);
    });

    tearDown(() async {
      await db.close();
    });

    Future<void> addReceipt({
      required String id,
      DateTime? date,
      String status = 'draft',
    }) async {
      final d = date ?? DateTime(2026, 7, 15, 12);
      await receipts.insert(ReceiptsCompanion(
        id: Value(id),
        userId: const Value(kUserId),
        storeName: const Value('Пятёрочка'),
        totalAmount: const Value(10000),
        receiptDate: Value(d),
        status: Value(status),
        currency: const Value('RUB'),
        createdAt: Value(d),
        updatedAt: Value(d),
        syncStatus: const Value('pending'),
      ));
    }

    Future<void> addItem({
      required String id,
      String receiptId = 'r1',
      int total = 5000,
    }) async {
      final d = DateTime(2026, 7, 15, 12);
      await items.insert(ReceiptItemsCompanion(
        id: Value(id),
        receiptId: Value(receiptId),
        originalName: const Value('Молоко'),
        quantity: const Value(1),
        unitPrice: Value(total),
        totalPrice: Value(total),
        isExcluded: const Value(false),
        createdAt: Value(d),
        updatedAt: Value(d),
        syncStatus: const Value('pending'),
      ));
    }

    test('вставка и чтение чека', () async {
      await addReceipt(id: 'r1');

      final row = await receipts.getById('r1');

      expect(row, isNotNull);
      expect(row!.totalAmount, 10000);
      expect(row.status, 'draft');
      expect(row.syncStatus, 'pending');
    });

    test('отсутствующий чек — null', () async {
      expect(await receipts.getById('missing'), isNull);
    });

    test('список чеков пользователя по дате убывающе', () async {
      await addReceipt(id: 'old', date: DateTime(2026, 7, 1, 12));
      await addReceipt(id: 'new', date: DateTime(2026, 7, 20, 12));

      final rows = await receipts.getByUser(kUserId);

      expect(rows.map((r) => r.id).toList(), ['new', 'old']);
    });

    test('updateReceipt меняет метаданные', () async {
      await addReceipt(id: 'r1');
      final row = await receipts.getById('r1');

      await receipts.updateReceipt(
        row!.copyWith(storeName: 'Лента', totalAmount: 20000),
      );

      final updated = await receipts.getById('r1');
      expect(updated!.storeName, 'Лента');
      expect(updated.totalAmount, 20000);
    });

    test('updateStatus меняет статус и updatedAt', () async {
      await addReceipt(id: 'r1');
      final before = (await receipts.getById('r1'))!.updatedAt;

      await receipts.updateStatus('r1', 'confirmed');

      final row = await receipts.getById('r1');
      expect(row!.status, 'confirmed');
      expect(row.updatedAt.isBefore(before), isFalse);
    });

    test('deleteById удаляет чек', () async {
      await addReceipt(id: 'r1');

      await receipts.deleteById('r1');

      expect(await receipts.getById('r1'), isNull);
    });

    test('позиции вставляются пакетом и читаются по id', () async {
      await addReceipt(id: 'r1');
      final d = DateTime(2026, 7, 15, 12);
      await items.insertAll([
        ReceiptItemsCompanion(
          id: const Value('i2'),
          receiptId: const Value('r1'),
          originalName: const Value('Хлеб'),
          quantity: const Value(1),
          unitPrice: const Value(4000),
          totalPrice: const Value(4000),
          isExcluded: const Value(false),
          createdAt: Value(d),
          updatedAt: Value(d),
          syncStatus: const Value('pending'),
        ),
        ReceiptItemsCompanion(
          id: const Value('i1'),
          receiptId: const Value('r1'),
          originalName: const Value('Молоко'),
          quantity: const Value(1),
          unitPrice: const Value(6000),
          totalPrice: const Value(6000),
          isExcluded: const Value(false),
          createdAt: Value(d),
          updatedAt: Value(d),
          syncStatus: const Value('pending'),
        ),
      ]);

      final rows = await items.getByReceiptId('r1');

      expect(rows.map((r) => r.id).toList(), ['i1', 'i2']);
    });

    test('updateItem меняет сумму позиции', () async {
      await addReceipt(id: 'r1');
      await addItem(id: 'i1');
      final row = (await items.getByReceiptId('r1')).single;

      await items.updateItem(row.copyWith(totalPrice: 7500));

      expect((await items.getByReceiptId('r1')).single.totalPrice, 7500);
    });

    test('deleteByReceiptId удаляет все позиции чека', () async {
      await addReceipt(id: 'r1');
      await addItem(id: 'i1');
      await addItem(id: 'i2');

      await items.deleteByReceiptId('r1');

      expect(await items.getByReceiptId('r1'), isEmpty);
    });

    test('deleteById удаляет одну позицию', () async {
      await addReceipt(id: 'r1');
      await addItem(id: 'i1');
      await addItem(id: 'i2');

      await items.deleteById('i1');

      expect(
        (await items.getByReceiptId('r1')).map((r) => r.id).toList(),
        ['i2'],
      );
    });
  }, skip: skip);
}