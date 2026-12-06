import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:budget_assistant/core/database/app_database.dart';
import 'package:budget_assistant/core/enums/transaction_enums.dart';
import 'package:budget_assistant/core/errors/result.dart';
import 'package:budget_assistant/features/transactions/domain/entities/transaction_ui_model.dart';
import 'package:budget_assistant/features/transactions/domain/repositories/transactions_log_repository.dart';
import 'package:budget_assistant/features/transactions/domain/usecases/mark_as_refund_usecase.dart';
import '../../../helpers/sqlite_probe.dart';
import '../../../helpers/test_db.dart';

class _MockLogRepo extends Mock implements TransactionsLogRepository {}

/// Этап 24 (D24-141): отказ СВЯЗЫВАНИЯ компенсаций не отменяет сторно.
/// Таблица операций удаляется внутри мока — после успешного создания
/// компенсации, ровно перед чтением id доходов.
TransactionUiModel _ui(String id) => TransactionUiModel(
      id: id,
      userId: kUserId,
      spaceId: null,
      accountId: kAccountId,
      categoryId: 'c1',
      type: TransactionType.expense,
      amountKopecks: 10000,
      currencyCode: 'RUB',
      date: DateTime.utc(2026, 7, 15),
      merchantName: null,
      comment: null,
      receiptId: null,
      isSplit: false,
      auditStatus: AuditStatus.verified,
      syncStatus: SyncStatus.pending,
      categoryName: 'Продукты',
      categoryColorHex: '#FF0000',
      memberDisplayName: null,
      memberColorHex: null,
    );

void main() {
  final skip = sqliteSkipReason();

  test('отказ связывания копий гасится, сторно остаётся успешным', () async {
    final db = openTestDb();
    addTearDown(db.close);
    final seed = TestSeed(db);
    await seed.base();

    Future<void> tx(String id) =>
        db.into(db.transactions).insert(TransactionsCompanion.insert(
              id: id,
              accountId: kAccountId,
              userId: kUserId,
              date: DateTime.utc(2026, 7, 15, 12),
              amount: 10000,
              type: TransactionType.expense,
              copyGroupId: const Value('g1'),
              createdAt: DateTime.utc(2026, 7, 15),
              updatedAt: DateTime.utc(2026, 7, 15),
            ));

    await tx('t1');
    await tx('t2');

    final repo = _MockLogRepo();
    when(() => repo.createCompensatingIncome('t1'))
        .thenAnswer((_) async {});
    when(() => repo.createCompensatingIncome('t2')).thenAnswer((_) async {
      await db.customStatement('PRAGMA foreign_keys = OFF');
      await db.customStatement('DROP TABLE IF EXISTS transactions');
    });

    final r = await MarkAsRefundUseCase(repo, db: db)(_ui('t1'));

    expect(r, isA<Success<void>>());
    verify(() => repo.createCompensatingIncome('t2')).called(1);
  }, skip: skip);
}