import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';
import 'package:mocktail/mocktail.dart';
import 'package:budget_assistant/core/enums/transaction_enums.dart';
import 'package:budget_assistant/features/transactions/domain/models/transaction.dart';
import 'package:budget_assistant/features/transactions/domain/entities/split_position_draft.dart';
import 'package:budget_assistant/features/transactions/domain/repositories/split_drafts_repository.dart';
import 'package:budget_assistant/features/transactions/domain/repositories/transactions_repository.dart';
import 'package:budget_assistant/features/transactions/domain/usecases/create_transaction_split_usecase.dart';

class _MockTxRepo extends Mock implements TransactionsRepository {}

class _MockDraftsRepo extends Mock implements SplitDraftsRepository {}

/// Этап 24: сохранение разделения транзакции (ТЗ 6.3.15.7).
/// Исходная получает is_split=TRUE и уходит в pending,
/// позиции пишутся как сплиты, локальный черновик удаляется.
Transaction _tx({String userId = 'u1'}) => Transaction(
      id: 't1',
      accountId: 'a1',
      userId: userId,
      date: DateTime.utc(2026, 7, 15),
      amount: 100000,
      type: TransactionType.expense,
      createdAt: DateTime.utc(2026, 7, 15),
      updatedAt: DateTime.utc(2026, 7, 15),
    );

SplitPositionDraft _pos({
  String id = 'p1',
  int amount = 60000,
  String categoryId = 'c1',
  String? description,
}) =>
    SplitPositionDraft(
      id: id,
      name: 'Позиция',
      amount: amount,
      categoryId: categoryId,
      description: description,
    );

void main() {
  setUpAll(() {
    registerFallbackValue(TransactionType.expense);
    registerFallbackValue(
      Transaction(
        id: 'fb',
        accountId: 'a',
        userId: 'u',
        date: DateTime.utc(2026),
        amount: 0,
        type: TransactionType.expense,
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
      ),
    );
  });

  late _MockTxRepo txRepo;
  late _MockDraftsRepo draftsRepo;
  late CreateTransactionSplitUseCase useCase;

  setUp(() {
    txRepo = _MockTxRepo();
    draftsRepo = _MockDraftsRepo();
    useCase = CreateTransactionSplitUseCase(
      repository: txRepo,
      drafts: draftsRepo,
      logger: Logger(level: Level.off),
    );
    when(() => txRepo.getTransactionById(any()))
        .thenAnswer((_) async => _tx());
    when(() => txRepo.updateTransaction(any(), any()))
        .thenAnswer((_) async {});
    when(() => draftsRepo.deleteByTransaction(any()))
        .thenAnswer((_) async {});
  });

  test('транзакция не найдена — StateError', () async {
    when(() => txRepo.getTransactionById(any()))
        .thenAnswer((_) async => null);

    await expectLater(
      () => useCase(
        transactionId: 'missing',
        positions: [_pos()],
        actorUserId: 'u1',
      ),
      throwsA(isA<StateError>()),
    );
    verifyNever(() => txRepo.updateTransaction(any(), any()));
  });

  test('не владелец не может разделить — StateError без записи', () async {
    await expectLater(
      () => useCase(
        transactionId: 't1',
        positions: [_pos()],
        actorUserId: 'other',
      ),
      throwsA(isA<StateError>()),
    );
    verifyNever(() => txRepo.updateTransaction(any(), any()));
  });

  test('позиции сохраняются как сплиты с pending', () async {
    final splits = await useCase(
      transactionId: 't1',
      positions: [
        _pos(id: 'p1', amount: 60000),
        _pos(id: 'p2', amount: 40000, categoryId: 'c2'),
      ],
      actorUserId: 'u1',
    );

    expect(splits.length, 2);
    expect(splits.map((s) => s.transactionId).toSet(), {'t1'});
    expect(splits.every((s) => s.syncStatus == SyncStatus.pending), isTrue);
    expect(splits.map((s) => s.amount).toList(), [60000, 40000]);

    final capturedTx = verify(() => txRepo.updateTransaction(
          captureAny(),
          any(),
        )).captured.single as Transaction;
    expect(capturedTx.isSplit, isTrue);
    expect(capturedTx.syncStatus, SyncStatus.pending);
  });

  test('description не задан — сохраняется как null', () async {
    final splits = await useCase(
      transactionId: 't1',
      positions: [_pos(description: null)],
      actorUserId: 'u1',
    );

    expect(splits.single.description, isNull);
  });

  test('пустой и пробельный description превращаются в null', () async {
    final empty = await useCase(
      transactionId: 't1',
      positions: [_pos(description: '')],
      actorUserId: 'u1',
    );
    final blank = await useCase(
      transactionId: 't1',
      positions: [_pos(description: '   ')],
      actorUserId: 'u1',
    );

    expect(empty.single.description, isNull);
    expect(blank.single.description, isNull);
  });

  test('description обрезается от пробелов', () async {
    final splits = await useCase(
      transactionId: 't1',
      positions: [_pos(description: '  еда на неделю  ')],
      actorUserId: 'u1',
    );

    expect(splits.single.description, 'еда на неделю');
  });

  test('черновик удаляется после сохранения сплитов', () async {
    await useCase(
      transactionId: 't1',
      positions: [_pos()],
      actorUserId: 'u1',
    );

    verify(() => draftsRepo.deleteByTransaction('t1')).called(1);
  });

  test('сначала обновляется транзакция, потом удаляется черновик', () async {
    final order = <String>[];
    when(() => txRepo.updateTransaction(any(), any())).thenAnswer((_) async {
      order.add('update');
    });
    when(() => draftsRepo.deleteByTransaction(any())).thenAnswer((_) async {
      order.add('draft-delete');
    });

    await useCase(
      transactionId: 't1',
      positions: [_pos()],
      actorUserId: 'u1',
    );

    expect(order, ['update', 'draft-delete']);
  });

  test('ошибка репозитория пробрасывается', () async {
    when(() => txRepo.updateTransaction(any(), any()))
        .thenThrow(Exception('db down'));

    await expectLater(
      () => useCase(
        transactionId: 't1',
        positions: [_pos()],
        actorUserId: 'u1',
      ),
      throwsA(isA<Exception>()),
    );
  });

  test('пустой список позиций — is_split ставится, черновик удаляется',
      () async {
    final splits = await useCase(
      transactionId: 't1',
      positions: const [],
      actorUserId: 'u1',
    );

    expect(splits, isEmpty);
    final capturedTx = verify(() => txRepo.updateTransaction(
          captureAny(),
          any(),
        )).captured.single as Transaction;
    expect(capturedTx.isSplit, isTrue);
    verify(() => draftsRepo.deleteByTransaction('t1')).called(1);
  });
}