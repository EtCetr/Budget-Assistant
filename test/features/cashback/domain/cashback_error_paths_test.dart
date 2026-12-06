import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';
import 'package:mocktail/mocktail.dart';
import 'package:budget_assistant/features/cashback/domain/entities/cashback_account_ref.dart';
import 'package:budget_assistant/features/cashback/domain/usecases/calculate_cashback_matrix_usecase.dart';
import 'package:budget_assistant/features/cashback/domain/usecases/calculate_cashback_usecase.dart';
import 'package:budget_assistant/features/cashback/domain/usecases/get_cashback_cycle_bounds_usecase.dart';

class _MockDate extends Mock implements DateTime {}

class _MockCalc extends Mock implements CalculateCashbackUseCase {}

class _MockAccountRef extends Mock implements CashbackAccountRef {}

/// Этап 24 (D24-155): отказы кэшбэка пробрасываются.
/// Единственная операция в try границ цикла — now.toLocal(),
/// поэтому отказ инъектируется моком DateTime.
void main() {
  setUpAll(() => registerFallbackValue(DateTime.utc(2026)));

  test('границы цикла: отказ конвертации времени пробрасывается', () {
    final broken = _MockDate();
    when(() => broken.toLocal()).thenThrow(Exception('bad clock'));

    expect(
      () => GetCashbackCycleBoundsUseCase(logger: Logger(level: Level.off))(
        now: broken,
        lifetimeType: 'weekly',
      ),
      throwsA(isA<Exception>()),
    );
  });

  test('матрица выгоды: отказ расчёта пробрасывается', () async {
    final calc = _MockCalc();
    when(() => calc(
          accountId: any(named: 'accountId'),
          now: any(named: 'now'),
        )).thenThrow(Exception('db down'));

    final account = _MockAccountRef();
    when(() => account.id).thenReturn('a1');

    await expectLater(
      CalculateCashbackMatrixUseCase(
        calculateCashback: calc,
        logger: Logger(level: Level.off),
      )(now: DateTime.utc(2026, 7, 15), accounts: [account]),
      throwsA(isA<Exception>()),
    );
  });
}