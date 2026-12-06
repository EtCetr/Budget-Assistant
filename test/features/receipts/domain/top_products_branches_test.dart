import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';
import 'package:mocktail/mocktail.dart';
import 'package:budget_assistant/features/receipts/domain/entities/product_analytics_cache_entry.dart';
import 'package:budget_assistant/features/receipts/domain/entities/product_analytics_models.dart';
import 'package:budget_assistant/features/receipts/domain/usecases/calculate_price_trend_usecase.dart';
import 'package:budget_assistant/features/receipts/domain/usecases/calculate_top_products_usecase.dart';

class _MockTrend extends Mock implements CalculatePriceTrendUseCase {}

/// Этап 24: тай-брейк по тратам при равных покупках; отказ тренда гасится.
ProductAnalyticsCacheEntry _e({
  required String hash,
  int purchases = 2,
  int spend = 10000,
}) =>
    ProductAnalyticsCacheEntry(
      id: 'e-$hash',
      userId: 'u1',
      day: '2026-07-15',
      productHash: hash,
      purchases: purchases,
      totalSpendKopecks: spend,
      totalQuantity: 1,
      avgPriceKopecks: spend,
      updatedAt: DateTime.utc(2026, 7, 15),
    );

void main() {
  setUpAll(() => registerFallbackValue(<PricePoint>[]));

  late _MockTrend trend;
  late CalculateTopProductsUseCase useCase;

  setUp(() {
    trend = _MockTrend();
    when(() => trend.call(any())).thenReturn(PriceTrend.stable);
    useCase = CalculateTopProductsUseCase(
      trendUseCase: trend,
      logger: Logger(level: Level.off),
    );
  });

  test('равные покупки — выше тот, где больше трат', () {
    final r = useCase(
      entries: [
        _e(hash: 'aaaaaaaa1111', spend: 10000),
        _e(hash: 'bbbbbbbb2222', spend: 50000),
      ],
      namesByHash: const {},
    );

    expect(r.map((e) => e.productHash).toList(),
        ['bbbbbbbb2222', 'aaaaaaaa1111']);
  });

  test('отказ расчёта тренда даёт пустой отчёт', () {
    when(() => trend.call(any())).thenThrow(Exception('trend down'));

    final r = useCase(entries: [_e(hash: 'aaaaaaaa1111')], namesByHash: const {});

    expect(r, isEmpty);
  });
}