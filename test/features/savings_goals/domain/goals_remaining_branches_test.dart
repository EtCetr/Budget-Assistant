import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';
import 'package:mocktail/mocktail.dart';
import 'package:budget_assistant/features/cashback/domain/usecases/convert_currency_usecase.dart';
import 'package:budget_assistant/features/savings_goals/domain/entities/savings_goal.dart';
import 'package:budget_assistant/features/savings_goals/domain/usecases/calculate_archive_stats_usecase.dart';
import 'package:budget_assistant/features/savings_goals/domain/usecases/sort_goals_table_usecase.dart';
import '../../../helpers/fake_savings_goals_repository.dart';

class _MockConvert extends Mock implements ConvertCurrencyUseCase {}

class _MockGoal extends Mock implements SavingsGoal {}

/// Этап 24: цель без дедлайна уходит вниз; валютный архив конвертируется;
/// отказ сравнения и конвертера пробрасывается.
void main() {
  test('цель без дедлайна ниже цели с дедлайном', () {
    final withDeadline = makeGoal(
      id: 'g1',
      deadline: DateTime.utc(2026, 12, 31),
    );
    final without = makeGoal(id: 'g2');

    final r = SortGoalsTableUseCase(logger: Logger(level: Level.off))(
      goals: [without, withDeadline],
      field: GoalSortField.deadline,
      ascending: true,
    );

    expect(r.map((g) => g.id).toList(), ['g1', 'g2']);
  });

  test('отказ сравнения пробрасывается', () {
    final broken = _MockGoal();
    when(() => broken.name).thenThrow(Exception('bad goal'));

    expect(
      () => SortGoalsTableUseCase(logger: Logger(level: Level.off))(
        goals: [broken, makeGoal(id: 'g2')],
        field: GoalSortField.name,
        ascending: true,
      ),
      throwsA(isA<Exception>()),
    );
  });

  test('валютная цель архива конвертируется в базовую валюту', () async {
    final convert = _MockConvert();
    when(() => convert(
          amountKopecks: any(named: 'amountKopecks'),
          fromCurrency: any(named: 'fromCurrency'),
          toCurrency: any(named: 'toCurrency'),
          dateUtc: any(named: 'dateUtc'),
        )).thenAnswer((_) async => 900000);

    final r = await CalculateArchiveStatsUseCase(
      convertCurrency: convert,
      logger: Logger(level: Level.off),
    )(
      goals: [makeGoal(id: 'g1', currency: 'USD', current: 10000)],
      baseCurrency: 'RUB',
    );

    expect(r.totalSavedKopecks, 900000);
    expect(r.hasStaleRates, isFalse);
  });

  test('отказ конвертера пробрасывается', () async {
    final convert = _MockConvert();
    when(() => convert(
          amountKopecks: any(named: 'amountKopecks'),
          fromCurrency: any(named: 'fromCurrency'),
          toCurrency: any(named: 'toCurrency'),
          dateUtc: any(named: 'dateUtc'),
        )).thenThrow(Exception('rates down'));

    await expectLater(
      CalculateArchiveStatsUseCase(
        convertCurrency: convert,
        logger: Logger(level: Level.off),
      )(
        goals: [makeGoal(id: 'g1', currency: 'USD', current: 10000)],
        baseCurrency: 'RUB',
      ),
      throwsA(isA<Exception>()),
    );
  });
}