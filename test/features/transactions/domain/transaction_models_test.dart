import 'package:flutter_test/flutter_test.dart';
import 'package:budget_assistant/core/enums/transaction_enums.dart';
import 'package:budget_assistant/features/transactions/domain/entities/transaction_day_group.dart';
import 'package:budget_assistant/features/transactions/domain/entities/transaction_ui_model.dart';
import 'package:budget_assistant/features/transactions/domain/models/transaction.dart';
import 'package:budget_assistant/features/transactions/domain/models/transaction_draft.dart';

/// Этап 24: контракты моделей транзакций.
/// Offline-First: новая запись всегда sync_status = pending.
/// Флаги аналитики по умолчанию выключены — иначе P&L исказится.
Transaction _tx() => Transaction(
      id: 't1',
      accountId: 'a1',
      userId: 'u1',
      date: DateTime.utc(2026, 7, 15),
      amount: 100000,
      type: TransactionType.expense,
      createdAt: DateTime.utc(2026, 7, 15),
      updatedAt: DateTime.utc(2026, 7, 15),
    );

TransactionUiModel _ui({String id = 't1'}) => TransactionUiModel(
      id: id,
      userId: 'u1',
      spaceId: null,
      accountId: 'a1',
      categoryId: 'c1',
      type: TransactionType.expense,
      amountKopecks: 100000,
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
  group('Transaction', () {
    test('Offline-First дефолты: pending и verified', () {
      final tx = _tx();

      expect(tx.syncStatus, SyncStatus.pending);
      expect(tx.auditStatus, AuditStatus.verified);
    });

    test('флаги аналитики по умолчанию выключены', () {
      final tx = _tx();

      expect(tx.isSplit, isFalse);
      expect(tx.isLargeExpense, isFalse);
      expect(tx.isHiddenByCalendar, isFalse);
      expect(tx.isArchivedForSpace, isFalse);
      expect(tx.isWithdrawal, isFalse);
      expect(tx.businessMirror, isFalse);
      expect(tx.isUserEdited, isFalse);
    });

    test('copyWith ставит is_split и возвращает запись в очередь синка', () {
      final tx = _tx().copyWith(isSplit: true);

      expect(tx.isSplit, isTrue);
      expect(tx.syncStatus, SyncStatus.pending);
      expect(tx.id, 't1');
      expect(tx.amount, 100000);
    });

    test('блокировка синка хранится монотонными миллисекундами', () {
      final tx = _tx().copyWith(
        syncLockedStartedAt: 5000,
        syncLockedDurationMs: 60000,
      );

      expect(tx.syncLockedStartedAt, 5000);
      expect(tx.syncLockedDurationMs, 60000);
    });
  });

  group('TransactionDraft', () {
    test('создание: id и сплиты не заданы', () {
      final draft = TransactionDraft(
        accountId: 'a1',
        date: DateTime.utc(2026, 7, 15),
        amount: 100000,
        type: TransactionType.expense,
      );

      expect(draft.id, isNull);
      expect(draft.splits, isNull);
      expect(draft.isWithdrawal, isNull);
    });

    test('позиция сплита: createdAt null для новой, задан при правке', () {
      const fresh = TransactionSplitDraft(
        categoryId: 'c1',
        amount: 5000,
      );
      final existing = fresh.copyWith(
        id: 's1',
        createdAt: DateTime.utc(2026, 7, 1),
      );

      expect(fresh.id, isNull);
      expect(fresh.createdAt, isNull);
      expect(existing.id, 's1');
      expect(existing.createdAt, DateTime.utc(2026, 7, 1));
    });
  });

  group('UI-модели журнала', () {
    test('группа копий по умолчанию пуста (D24-9)', () {
      final ui = _ui();

      expect(ui.copyGroupId, isNull);
      expect(ui.hasPersonalCopy, isFalse);
      expect(ui.groupSpaceIds, isEmpty);
      expect(ui.isHiddenByCalendar, isFalse);
      expect(ui.isLargeExpense, isFalse);
    });

    test('страница и сводка дня хранят счётчики и флаг продолжения', () {
      final page = TransactionPageUi(items: [_ui()], hasMore: true);
      final group = TransactionDayGroupUi(
        day: DateTime.utc(2026, 7, 15),
        title: '15 июля',
        summary: const DaySummaryUi(
          spentKopecks: 100000,
          incomeKopecks: 0,
          operationsCount: 1,
        ),
        transactions: page.items,
      );

      expect(page.hasMore, isTrue);
      expect(group.summary.operationsCount, 1);
      expect(group.summary.spentKopecks, 100000);
      expect(group.transactions.length, 1);
    });
  });
}