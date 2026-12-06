import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';
import 'package:mocktail/mocktail.dart';
import 'package:budget_assistant/core/enums/transaction_enums.dart';
import 'package:budget_assistant/core/errors/result.dart';
import 'package:budget_assistant/features/cashback/domain/usecases/convert_currency_usecase.dart';
import 'package:budget_assistant/features/savings_goals/domain/entities/savings_goal_form_draft.dart';
import 'package:budget_assistant/features/savings_goals/domain/usecases/build_accumulation_chart_usecase.dart';
import 'package:budget_assistant/features/savings_goals/domain/usecases/calculate_savings_forecast_usecase.dart';
import 'package:budget_assistant/features/savings_goals/domain/usecases/calculate_savings_goals_summary_usecase.dart';
import 'package:budget_assistant/features/savings_goals/domain/usecases/update_savings_goal_progress_usecase.dart';
import 'package:budget_assistant/features/savings_goals/domain/usecases/validate_savings_goal_form_usecase.dart';
import 'package:budget_assistant/features/savings_goals/domain/usecases/withdraw_from_savings_goal_usecase.dart';
import 'package:budget_assistant/features/transactions/domain/models/transaction.dart';
import 'package:budget_assistant/features/transactions/domain/models/transaction_draft.dart';
import 'package:budget_assistant/features/transactions/domain/usecases/create_transaction_usecase.dart';
import '../../../helpers/fake_account_repository.dart';
import '../../../helpers/fake_savings_goals_repository.dart';

class _MockConvert extends Mock implements ConvertCurrencyUseCase {}

class _MockCreateTx extends Mock implements CreateTransactionUseCase {}

class _MockDraft extends Mock implements SavingsGoalFormDraft {}

/// Этап 24 (D24-150/152): отказы портов целей.
/// Валидация формы — отказ инъектируется в мок черновика (геттер name).
void main() {
  setUpAll(() {
    registerFallbackValue(DateTime.utc(2026));
    registerFallbackValue(
      TransactionDraft(
        accountId: 'a1',
        date: DateTime.utc(2026, 7, 15),
        amount: 1,
        type: TransactionType.expense,
      ),
    );
  });

  late Logger logger;
  late _MockConvert convert;

  setUp(() {
    logger = Logger(level: Level.off);
    convert = _MockConvert();
    when(() => convert(
          amountKopecks: any(named: 'amountKopecks'),
          fromCurrency: any(named: 'fromCurrency'),
          toCurrency: any(named: 'toCurrency'),
          dateUtc: any(named: 'dateUtc'),
        )).thenThrow(Exception('rates down'));
  });

  test('прогресс цели: отказ репозитория пробрасывается', () async {
    final repo = FakeSavingsGoalsRepository()..error = Exception('db down');

    await expectLater(
      UpdateSavingsGoalProgressUseCase(repository: repo, logger: logger)(
        goalId: 'g1',
        deltaKopecks: 1000,
      ),
      throwsA(isA<Exception>()),
    );
  });

  test('валидация формы: отказ чтения черновика пробрасывается', () {
    final draft = _MockDraft();
    when(() => draft.name).thenThrow(Exception('bad draft'));

    expect(
      () => ValidateSavingsGoalFormUseCase(logger: logger)(draft),
      throwsA(isA<Exception>()),
    );
  });

  test('прогноз: отказ конвертера пробрасывается', () async {
    final now = DateTime.utc(2026, 7, 15, 12);

    await expectLater(
      CalculateSavingsForecastUseCase(
        convertCurrency: convert,
        logger: logger,
      )(
        savingsTransactions: [
          Transaction(
            id: 't1',
            accountId: 'a1',
            userId: 'u1',
            date: now.subtract(const Duration(days: 1)),
            amount: 10000,
            type: TransactionType.expense,
            createdAt: now,
            updatedAt: now,
          ),
        ],
        accounts: [makeAccount(id: 'a1')],
        baseCurrency: 'RUB',
        now: now,
        projectUntil: now.add(const Duration(days: 30)),
        startCumulativeKopecks: 0,
        startDate: now.subtract(const Duration(days: 10)),
      ),
      throwsA(isA<Exception>()),
    );
  });

  test('сводка целей: отказ конвертера пробрасывается', () async {
    await expectLater(
      CalculateSavingsGoalsSummaryUseCase(
        convertCurrency: convert,
        logger: logger,
      )(
        baseCurrency: 'RUB',
        goals: [makeGoal(id: 'g1', currency: 'USD')],
      ),
      throwsA(isA<Exception>()),
    );
  });

  test('график накопления: отказ конвертера пробрасывается', () async {
    final now = DateTime.utc(2026, 7, 15, 12);

    await expectLater(
      BuildAccumulationChartUseCase(
        forecast: CalculateSavingsForecastUseCase(
          convertCurrency: convert,
          logger: logger,
        ),
        convertCurrency: convert,
        logger: logger,
      )(
        goals: [makeGoal(id: 'g1')],
        savingsTransactions: const [],
        accounts: const [],
        baseCurrency: 'RUB',
        periodStart: DateTime.utc(2026, 1, 1),
        periodEnd: now,
        now: now,
      ),
      throwsA(isA<Exception>()),
    );
  });

  test('изъятие: отказ создания операции превращается в Error', () async {
    final createTx = _MockCreateTx();
    when(() => createTx(
          draft: any(named: 'draft'),
          userId: any(named: 'userId'),
        )).thenThrow(Exception('db down'));

    final r = await WithdrawFromSavingsGoalUseCase(
      createTransaction: createTx,
      logger: logger,
    )(
      goal: makeGoal(id: 'g1', current: 50000),
      accountId: 'a1',
      amountKopecks: 10000,
      userId: 'u1',
    );

    expect(r, isA<Error<Transaction>>());
  });
}