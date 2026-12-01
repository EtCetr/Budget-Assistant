import 'package:flutter_test/flutter_test.dart';
import 'package:budget_assistant/features/transactions/domain/entities/transactions_filter_state.dart';

/// Этап 24: признак «есть активные фильтры» для журнала операций.
/// ВАЖНО: скоуп (Все / Личное / Семейные) фильтром НЕ считается —
/// это режим просмотра, а не сужение выборки.
void main() {
  const empty = TransactionsFilterState();

  test('по умолчанию активных фильтров нет', () {
    expect(empty.hasActiveFilters, isFalse);
  });

  test('скоуп сам по себе не считается фильтром', () {
    expect(
      empty.copyWith(scope: TransactionsScope.family).hasActiveFilters,
      isFalse,
    );
    expect(
      empty.copyWith(scope: TransactionsScope.mine).hasActiveFilters,
      isFalse,
    );
  });

  test('тип операции считается фильтром', () {
    expect(
      empty.copyWith(type: TransactionTypeFilter.expense).hasActiveFilters,
      isTrue,
    );
  });

  test('выбранные категории и счета считаются фильтром', () {
    expect(
      empty.copyWith(categoryIds: ['c1']).hasActiveFilters,
      isTrue,
    );
    expect(
      empty.copyWith(accountIds: ['a1']).hasActiveFilters,
      isTrue,
    );
  });

  test('период считается фильтром', () {
    expect(
      empty.copyWith(period: TransactionsPeriodPreset.month).hasActiveFilters,
      isTrue,
    );
  });

  test('границы суммы считаются фильтром', () {
    expect(
      empty.copyWith(amountFromKopecks: 1000).hasActiveFilters,
      isTrue,
    );
    expect(
      empty.copyWith(amountToKopecks: 5000).hasActiveFilters,
      isTrue,
    );
    expect(
      empty.copyWith(amountFromKopecks: 0).hasActiveFilters,
      isTrue,
    );
  });

  test('каждый булев тумблер считается фильтром', () {
    final variants = <TransactionsFilterState>[
      empty.copyWith(onlyWithReceipt: true),
      empty.copyWith(onlySplit: true),
      empty.copyWith(onlyDebts: true),
      empty.copyWith(onlySecret: true),
      empty.copyWith(excludeOwn: true),
      empty.copyWith(excludeLargeExpenses: true),
    ];

    for (final v in variants) {
      expect(v.hasActiveFilters, isTrue);
    }
  });

  test('поиск из пробелов фильтром не считается', () {
    expect(empty.copyWith(search: '   ').hasActiveFilters, isFalse);
    expect(empty.copyWith(search: '').hasActiveFilters, isFalse);
  });

  test('непустой поиск считается фильтром', () {
    expect(empty.copyWith(search: ' молоко ').hasActiveFilters, isTrue);
  });

  test('сброс единственного фильтра возвращает состояние без фильтров', () {
    final filtered = empty.copyWith(type: TransactionTypeFilter.income);

    expect(filtered.hasActiveFilters, isTrue);
    expect(
      filtered.copyWith(type: TransactionTypeFilter.all).hasActiveFilters,
      isFalse,
    );
  });
}