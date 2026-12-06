import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';
import 'package:mocktail/mocktail.dart';
import 'package:budget_assistant/core/enums/transaction_enums.dart';
import 'package:budget_assistant/features/debts/domain/usecases/calculate_debts_stats_usecase.dart';
import 'package:budget_assistant/features/debts/domain/usecases/check_overdue_debts_usecase.dart';
import 'package:budget_assistant/features/debts/domain/usecases/close_debt_usecase.dart';
import 'package:budget_assistant/features/debts/domain/services/system_category_port.dart';
import 'package:budget_assistant/features/transactions/domain/models/transaction.dart';
import 'package:budget_assistant/features/transactions/domain/models/transaction_split.dart';
import 'package:budget_assistant/features/transactions/domain/repositories/transactions_repository.dart';
import '../../../helpers/fake_debts_repository.dart';

class _MockTxRepo extends Mock implements TransactionsRepository {}

class _MockSystemCategory extends Mock implements SystemCategoryPort {}

/// Этап 24: месяц исходной траты берётся из связанной операции;
/// статистика и просрочка работают без явного nowUtc.
void main() {
  setUpAll(() {
    registerFallbackValue(Transaction(
      id: 'fb',
      accountId: 'a',
      userId: 'u',
      date: DateTime.utc(2026),
      amount: 0,
      type: TransactionType.expense,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    ));
    registerFallbackValue(<TransactionSplit>[]);
  });

  test('дата исходной операции задаёт сценарий А', () async {
    final debts = FakeDebtsRepository();
    final now = DateTime.now().toUtc();
    debts.debts['d1'] = makeDebt(
      id: 'd1',
      createdBy: 'debt',
      originalTransactionId: 't1',
      createdAt: DateTime.utc(2020, 1, 1),
    );

    final txRepo = _MockTxRepo();
    when(() => txRepo.getTransactionById('t1')).thenAnswer((_) async =>
        Transaction(
          id: 't1',
          accountId: 'a1',
          userId: 'debt',
          date: now,
          amount: 100000,
          type: TransactionType.expense,
          customCategoryId: 'c9',
          createdAt: now,
          updatedAt: now,
        ));
    when(() => txRepo.createTransaction(any(), any()))
        .thenAnswer((_) async {});

    final useCase = CloseDebtUseCase(
      debtsRepository: debts,
      transactionsRepository: txRepo,
      systemCategory: _MockSystemCategory(),
      logger: Logger(level: Level.off),
    );

    await useCase(
      debtId: 'd1',
      actorUserId: 'debt',
      compensationAccountId: 'a1',
    );

    final created = verify(() => txRepo.createTransaction(captureAny(), any()))
        .captured
        .cast<Transaction>();
    expect(created, isNotEmpty);
    expect(created.first.comment, contains('сценарий А'));
    expect(created.first.customCategoryId, 'c1');
  });

  test('авто-закрытие при отказе репозитория пробрасывается', () async {
    final debts = FakeDebtsRepository()..error = Exception('db down');

    await expectLater(
      CloseDebtUseCase(
        debtsRepository: debts,
        transactionsRepository: _MockTxRepo(),
        systemCategory: _MockSystemCategory(),
        logger: Logger(level: Level.off),
      ).autoResolveLinked(transactionId: 't1'),
      throwsA(isA<Exception>()),
    );
  });

  test('статистика без nowUtc берёт текущее время', () {
    final past = DateTime.now().toUtc().subtract(const Duration(days: 5));
    final debts = [
      makeDebt(id: 'd1', createdBy: 'u1', debtorId: 'u1', dueDate: past),
    ];

    final stats = CalculateDebtsStatsUseCase()(debts, userId: 'u1');

    expect(stats.payableTotalKopecks, 100000);
    expect(stats.overdueCount, 1);
  });

  test('просрочка без nowUtc берёт текущее время', () {
    final past = DateTime.now().toUtc().subtract(const Duration(days: 5));
    final debts = [
      makeDebt(id: 'd1', createdBy: 'u1', dueDate: past),
      makeDebt(id: 'd2', createdBy: 'u1'),
    ];

    final overdue = CheckOverdueDebtsUseCase()(debts);

    expect(overdue.map((d) => d.id).toList(), ['d1']);
  });
}