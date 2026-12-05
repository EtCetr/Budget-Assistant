// Этап 24 (D24-121): SecrecyConfig создаётся НЕконстантно намеренно —
// const-вычисление уходит в компиляцию и не отмечает строку конструктора
// в lcov. Поведение проверяется assertions ниже, поэтому линт подавлен.
// ignore_for_file: prefer_const_constructors
import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';
import 'package:mocktail/mocktail.dart';
import 'package:budget_assistant/core/database/app_database.dart';
import 'package:budget_assistant/core/enums/transaction_enums.dart';
import 'package:budget_assistant/core/errors/result.dart';
import 'package:budget_assistant/core/ports/clock_port.dart';
import 'package:budget_assistant/core/ports/savings_goal_progress_port.dart';
import 'package:budget_assistant/features/transactions/domain/models/secrecy_config.dart';
import 'package:budget_assistant/features/transactions/domain/models/transaction.dart';
import 'package:budget_assistant/features/transactions/domain/models/transaction_draft.dart';
import 'package:budget_assistant/features/transactions/domain/models/transaction_split.dart';
import 'package:budget_assistant/features/transactions/domain/repositories/transactions_repository.dart';
import 'package:budget_assistant/features/transactions/domain/usecases/create_transaction_usecase.dart';
import 'package:budget_assistant/features/transactions/domain/usecases/update_transaction_usecase.dart';
import 'package:budget_assistant/features/transactions/domain/validation/transaction_validator.dart';
import '../../../helpers/sqlite_probe.dart';
import '../../../helpers/test_db.dart';

class _MockTxRepo extends Mock implements TransactionsRepository {}

class _MockClock extends Mock implements ClockPort {}

class _MockGoalPort extends Mock implements SavingsGoalProgressPort {}

/// Этап 24: создание и правка операции — сплиты, блокировка синка,
/// порт прогресса цели, ветки ошибок.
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

TransactionDraft _draft({
  String? id,
  int amount = 100000,
  TransactionType type = TransactionType.expense,
  String? comment,
  String? goalId,
  bool? isWithdrawal,
  List<TransactionSplitDraft>? splits,
  String? originalCurrency,
  int? originalAmount,
}) =>
    TransactionDraft(
      id: id,
      accountId: 'a1',
      date: DateTime.utc(2026, 7, 15),
      amount: amount,
      type: type,
      comment: comment,
      savingsGoalId: goalId,
      isWithdrawal: isWithdrawal,
      splits: splits,
      originalCurrency: originalCurrency,
      originalAmount: originalAmount,
    );

void main() {
  final skip = sqliteSkipReason();

  setUpAll(() {
    registerFallbackValue(_tx());
    registerFallbackValue(<TransactionSplit>[]);
  });

  late _MockTxRepo repo;
  late _MockClock clock;
  late _MockGoalPort goalPort;
  late Logger logger;

  setUp(() {
    repo = _MockTxRepo();
    clock = _MockClock();
    goalPort = _MockGoalPort();
    logger = Logger(level: Level.off);
    when(() => clock.elapsedRealtimeMs()).thenAnswer((_) async => 5000);
    when(() => repo.createTransaction(any(), any())).thenAnswer((_) async {});
    when(() => repo.updateTransaction(any(), any())).thenAnswer((_) async {});
    when(() => repo.getTransactionById(any()))
        .thenAnswer((_) async => _tx());
    when(() => goalPort.updateProgress(
          goalId: any(named: 'goalId'),
          deltaKopecks: any(named: 'deltaKopecks'),
          draftAmountKopecks: any(named: 'draftAmountKopecks'),
        )).thenAnswer((_) async {});
  });

  CreateTransactionUseCase create({bool withPort = false}) =>
      CreateTransactionUseCase(
        repository: repo,
        logger: logger,
        clock: clock,
        savingsGoalProgressPort: withPort ? goalPort : null,
      );

  group('Создание', () {
    test('позиции черновика превращаются в сплиты, is_split ставится',
        () async {
      final r = await create()(
        draft: _draft(splits: const [
          TransactionSplitDraft(categoryId: 'c1', amount: 60000),
          TransactionSplitDraft(
            id: 's2',
            categoryId: 'c2',
            amount: 40000,
            description: 'еда',
          ),
        ]),
        userId: 'u1',
      );

      expect(r, isA<Success<Transaction>>());
      expect((r as Success<Transaction>).value.isSplit, isTrue);
      final splits = verify(() => repo.createTransaction(any(), captureAny()))
          .captured
          .single as List<TransactionSplit>;
      expect(splits.length, 2);
      expect(splits.every((s) => s.syncStatus == SyncStatus.pending), isTrue);
      expect(splits[0].id, isNotEmpty);
      expect(splits[1].id, 's2');
      expect(splits[1].description, 'еда');
    });

    test('комментарий ставит isUserEdited', () async {
      final r = await create()(
        draft: _draft(comment: 'подарок'),
        userId: 'u1',
      );

      expect((r as Success<Transaction>).value.isUserEdited, isTrue);
    });

    test('отказ репозитория превращается в Error', () async {
      when(() => repo.createTransaction(any(), any()))
          .thenThrow(Exception('db down'));

      expect(
        await create()(draft: _draft(), userId: 'u1'),
        isA<Error<Transaction>>(),
      );
    });

    test('пополнение цели двигает прогресс с положительной дельтой',
        () async {
      await create(withPort: true)(
        draft: _draft(goalId: 'g1', amount: 30000),
        userId: 'u1',
      );

      verify(() => goalPort.updateProgress(
            goalId: 'g1',
            deltaKopecks: 30000,
            draftAmountKopecks: 30000,
          )).called(1);
    });

    test('изъятие даёт отрицательную дельту и не меняет draftAmount',
        () async {
      await create(withPort: true)(
        draft: _draft(
          goalId: 'g1',
          amount: 30000,
          type: TransactionType.income,
          isWithdrawal: true,
        ),
        userId: 'u1',
      );

      verify(() => goalPort.updateProgress(
            goalId: 'g1',
            deltaKopecks: -30000,
            draftAmountKopecks: null,
          )).called(1);
    });

    test('отказ порта прогресса не отменяет созданную операцию', () async {
      when(() => goalPort.updateProgress(
            goalId: any(named: 'goalId'),
            deltaKopecks: any(named: 'deltaKopecks'),
            draftAmountKopecks: any(named: 'draftAmountKopecks'),
          )).thenThrow(Exception('db down'));

      final r = await create(withPort: true)(
        draft: _draft(goalId: 'g1'),
        userId: 'u1',
      );

      expect(r, isA<Success<Transaction>>());
    });

    test('крупный расход получает монотонную блокировку синка', () async {
      final r = await create()(
        draft: _draft(amount: 500000),
        userId: 'u1',
        secrecyConfig: SecrecyConfig(
          enabled: true,
          threshold: 100000,
          timeoutSeconds: 60,
        ),
      );

      final tx = (r as Success<Transaction>).value;
      expect(tx.syncLockedStartedAt, 5000);
      expect(tx.syncLockedDurationMs, 60000);
    });

    test('выключенный режим секретности не блокирует синк', () async {
      final r = await create()(
        draft: _draft(amount: 500000),
        userId: 'u1',
        secrecyConfig: SecrecyConfig(
          enabled: false,
          threshold: 100000,
          timeoutSeconds: 60,
        ),
      );

      expect((r as Success<Transaction>).value.syncLockedStartedAt, isNull);
      verifyNever(() => clock.elapsedRealtimeMs());
    });
  });

  group('Правка', () {
    late AppDatabase db;

    setUp(() {
      db = openTestDb();
    });

    tearDown(() async {
      await db.close();
    });

    UpdateTransactionUseCase update() => UpdateTransactionUseCase(
          repository: repo,
          logger: logger,
          clock: clock,
          db: db,
        );

    test('нулевая сумма отклоняется валидацией без записи', () async {
      final r = await update()(
        draft: _draft(id: 't1', amount: 0),
        userId: 'u1',
      );

      expect(r, isA<Error<Transaction>>());
      verifyNever(() => repo.updateTransaction(any(), any()));
    });

    test('крупный расход получает блокировку, мелкая — снимает', () async {
      final locked = await update()(
        draft: _draft(id: 't1', amount: 500000),
        userId: 'u1',
        secrecyConfig: SecrecyConfig(
          enabled: true,
          threshold: 100000,
          timeoutSeconds: 30,
        ),
      );
      expect(
        (locked as Success<Transaction>).value.syncLockedDurationMs,
        30000,
      );

      final unlocked = await update()(
        draft: _draft(id: 't1', amount: 1000),
        userId: 'u1',
        secrecyConfig: SecrecyConfig(
          enabled: true,
          threshold: 100000,
          timeoutSeconds: 30,
        ),
      );
      expect(
        (unlocked as Success<Transaction>).value.syncLockedStartedAt,
        isNull,
      );
    });

    test('отказ репозитория превращается в Error', () async {
      when(() => repo.updateTransaction(any(), any()))
          .thenThrow(Exception('db down'));

      expect(
        await update()(draft: _draft(id: 't1'), userId: 'u1'),
        isA<Error<Transaction>>(),
      );
    });
  }, skip: skip);

  group('Валидатор', () {
    test('валюта без исходной суммы отклоняется', () {
      expect(
        TransactionValidator.validate(_draft(originalCurrency: 'USD')),
        isNotNull,
      );
      expect(
        TransactionValidator.validate(
          _draft(originalCurrency: 'USD', originalAmount: 0),
        ),
        isNotNull,
      );
      expect(
        TransactionValidator.validate(
          _draft(originalCurrency: 'USD', originalAmount: 12000),
        ),
        isNull,
      );
    });
  });
}