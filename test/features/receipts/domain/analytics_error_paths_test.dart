import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';
import 'package:mocktail/mocktail.dart';
import 'package:budget_assistant/features/receipts/domain/entities/product_analytics_cache_entry.dart';
import 'package:budget_assistant/features/receipts/domain/entities/product_analytics_models.dart';
import 'package:budget_assistant/features/receipts/domain/usecases/calculate_price_dynamics_usecase.dart';
import 'package:budget_assistant/features/receipts/domain/usecases/calculate_price_trend_usecase.dart';
import 'package:budget_assistant/features/receipts/domain/usecases/calculate_top_categories_usecase.dart';

class _MockPoint extends Mock implements PricePoint {}

class _MockEntry extends Mock implements ProductAnalyticsCacheEntry {}

class _MockProduct extends Mock implements TopProduct {}

/// Этап 24 (D24-150): отчёты аналитики гасят отказ чтения данных.
/// Отказ инъектируется в мок Freezed-сущности (первый читаемый геттер).
void main() {
  late Logger logger;

  setUp(() {
    logger = Logger(level: Level.off);
  });

  test('тренд цены: отказ чтения дня даёт stable', () {
    final points = List.generate(3, (_) {
      final p = _MockPoint();
      when(() => p.day).thenThrow(Exception('bad point'));
      return p;
    });

    expect(
      CalculatePriceTrendUseCase(logger: logger)(points),
      PriceTrend.stable,
    );
  });

  test('динамика цен: отказ чтения дня даёт пустой отчёт', () {
    final e = _MockEntry();
    when(() => e.day).thenThrow(Exception('bad entry'));

    expect(
      CalculatePriceDynamicsUseCase(logger: logger)(
        entries: [e],
        namesByHash: const {},
      ),
      isEmpty,
    );
  });

  test('категории товаров: отказ чтения категории даёт пустой отчёт', () {
    final p = _MockProduct();
    when(() => p.categoryId).thenThrow(Exception('bad product'));

    expect(
      CalculateTopCategoriesUseCase(logger: logger)(
        products: [p],
        totalSpendKopecks: 100000,
      ),
      isEmpty,
    );
  });
}