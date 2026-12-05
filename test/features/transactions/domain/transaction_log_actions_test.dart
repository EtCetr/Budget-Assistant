import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:budget_assistant/core/enums/transaction_enums.dart';
import 'package:budget_assistant/core/errors/result.dart';
import 'package:budget_assistant/features/transactions/domain/entities/transaction_day_group.dart';
import 'package:budget_assistant/features/transactions/domain/entities/transaction_ui_model.dart';
import 'package:budget_assistant/features/transactions/domain/entities/transactions_filter_state.dart';
import 'package:budget_assistant/features/transactions/domain/repositories/transactions_log_repository.dart';
import 'package:budget_assistant/features/transactions/domain/usecases/get_transactions_log_page_usecase.dart';
import 'package:budget_assistant/features/transactions/domain/usecases/hide_transaction_as_gift_usecase.dart';
import 'package:budget_assistant/features/transactions/domain/usecases/toggle_large_expense_usecase.dart';
import 'package:budget_assistant/features/transactions/domain/usecases/unhide_transaction_as_gift_usecase.dart';
import 'package:budget_assistant/features/transactions/domain/usecases/update_transaction_category_usecase.dart';

class _MockLogRepo extends Mock implements TransactionsLogRepository {}

/// Этап 24: action-UseCase журнала операций (long-press меню).
/// Каждый только делегирует репозиторию и оборачивает отказ в Failure.
TransactionUiModel _ui(String id) => TransactionUiModel(
      id: id,
      userId: 'u1',
      spaceId: null,
      accountId: 'a1',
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
  setUpAll(() {
    registerFallbackValue(const TransactionsFilterState());
  });

  late _MockLogRepo repo;

  setUp(() {
    repo = _MockLogRepo();
    when(() => repo.hideAsGift(any())).thenAnswer((_) async {});
    when(() => repo.unhideAsGift(any())).thenAnswer((_) async {});
    when(() => repo.toggleLargeExpense(any())).thenAnswer((_) async {});
    when(() => repo.updateCategory(
          transactionId: any(named: 'transactionId'),
          categoryId: any(named: 'categoryId'),
        )).thenAnswer((_) async {});
    when(() => repo.fetchPage(
          filter: any(named: 'filter'),
          currentUserId: any(named: 'currentUserId'),
          currentSpaceId: any(named: 'currentSpaceId'),
          limit: any(named: 'limit'),
          offset: any(named: 'offset'),
        )).thenAnswer((_) async => const []);
  });

  group('Засекретить как подарок', () {
    test('успех делегирует id', () async {
      final r = await HideTransactionAsGiftUseCase(repo)('t1');

      expect(r, isA<Success<void>>());
      verify(() => repo.hideAsGift('t1')).called(1);
    });

    test('отказ репозитория превращается в Error', () async {
      when(() => repo.hideAsGift(any())).thenThrow(Exception('db down'));

      expect(
        await HideTransactionAsGiftUseCase(repo)('t1'),
        isA<Error<void>>(),
      );
    });
  });

  group('Отменить подарок', () {
    test('успех делегирует id', () async {
      final r = await UnhideTransactionAsGiftUseCase(repo)('t1');

      expect(r, isA<Success<void>>());
      verify(() => repo.unhideAsGift('t1')).called(1);
    });

    test('отказ репозитория превращается в Error', () async {
      when(() => repo.unhideAsGift(any())).thenThrow(Exception('db down'));

      expect(
        await UnhideTransactionAsGiftUseCase(repo)('t1'),
        isA<Error<void>>(),
      );
    });
  });

  group('Смена категории', () {
    test('успех пробрасывает оба параметра', () async {
      final r = await UpdateTransactionCategoryUseCase(repo)(
        transactionId: 't1',
        categoryId: 'c2',
      );

      expect(r, isA<Success<void>>());
      verify(() => repo.updateCategory(transactionId: 't1', categoryId: 'c2'))
          .called(1);
    });

    test('отказ репозитория превращается в Error', () async {
      when(() => repo.updateCategory(
            transactionId: any(named: 'transactionId'),
            categoryId: any(named: 'categoryId'),
          )).thenThrow(Exception('db down'));

      expect(
        await UpdateTransactionCategoryUseCase(repo)(
          transactionId: 't1',
          categoryId: 'c2',
        ),
        isA<Error<void>>(),
      );
    });
  });

  group('Крупная трата', () {
    test('успех делегирует id', () async {
      final r = await ToggleLargeExpenseUseCase(repo)('t1');

      expect(r, isA<Success<void>>());
      verify(() => repo.toggleLargeExpense('t1')).called(1);
    });

    test('отказ репозитория превращается в Error', () async {
      when(() => repo.toggleLargeExpense(any()))
          .thenThrow(Exception('db down'));

      expect(
        await ToggleLargeExpenseUseCase(repo)('t1'),
        isA<Error<void>>(),
      );
    });
  });

  group('Страница журнала', () {
    test('отказ репозитория превращается в Error', () async {
      when(() => repo.fetchPage(
            filter: any(named: 'filter'),
            currentUserId: any(named: 'currentUserId'),
            currentSpaceId: any(named: 'currentSpaceId'),
            limit: any(named: 'limit'),
            offset: any(named: 'offset'),
          )).thenThrow(Exception('db down'));

      final r = await GetTransactionsLogPageUseCase(repo)(
        filter: const TransactionsFilterState(),
        currentUserId: 'u1',
        currentSpaceId: null,
        page: 0,
      );

      expect(r, isA<Error<TransactionPageUi>>());
    });

    test('полная страница даёт hasMore, смещение = page * pageSize', () async {
      when(() => repo.fetchPage(
            filter: any(named: 'filter'),
            currentUserId: any(named: 'currentUserId'),
            currentSpaceId: any(named: 'currentSpaceId'),
            limit: any(named: 'limit'),
            offset: any(named: 'offset'),
          )).thenAnswer((_) async => [_ui('t1'), _ui('t2')]);

      final r = await GetTransactionsLogPageUseCase(repo)(
        filter: const TransactionsFilterState(),
        currentUserId: 'u1',
        currentSpaceId: null,
        page: 2,
        pageSize: 2,
      );

      expect((r as Success<TransactionPageUi>).value.hasMore, isTrue);
      verify(() => repo.fetchPage(
            filter: any(named: 'filter'),
            currentUserId: 'u1',
            currentSpaceId: null,
            limit: 2,
            offset: 4,
          )).called(1);
    });
  });
}