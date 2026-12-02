import 'package:flutter_test/flutter_test.dart';
import 'package:budget_assistant/features/budget/domain/entities/budget_limit.dart';
import '../../../helpers/fake_account_repository.dart';

/// Этап 24: маппинг лимита и ипотеки в модели и обратно.
/// Деньги — целые копейки, проценты — базисные пункты.
/// BudgetLimit / Mortgage — ручные классы без оператора ==,
/// поэтому round-trip проверяется по полям.
BudgetLimit _limit() => BudgetLimit(
      id: 'lim-1',
      userId: 'u1',
      spaceId: 's1',
      categoryId: 'c1',
      year: 2026,
      month: 7,
      limitAmount: 1000000,
      alertPercent: 80,
      alertAmount: 50000,
      createdAt: DateTime.utc(2026, 7, 1),
      updatedAt: DateTime.utc(2026, 7, 2),
    );

void main() {
  group('BudgetLimit <-> BudgetLimitModel', () {
    test('round-trip сохраняет все поля', () {
      final original = _limit();

      final restored = BudgetLimit.fromModel(original.toModel());

      expect(restored.id, original.id);
      expect(restored.userId, original.userId);
      expect(restored.spaceId, original.spaceId);
      expect(restored.categoryId, original.categoryId);
      expect(restored.year, 2026);
      expect(restored.month, 7);
      expect(restored.limitAmount, 1000000);
      expect(restored.alertPercent, 80);
      expect(restored.alertAmount, 50000);
      expect(restored.createdAt, original.createdAt);
      expect(restored.updatedAt, original.updatedAt);
    });

    test('toModel переносит скоуп и суммы без изменений', () {
      final model = _limit().toModel();

      expect(model.spaceId, 's1');
      expect(model.limitAmount, 1000000);
      expect(model.alertPercent, 80);
      expect(model.alertAmount, 50000);
    });
  });

  group('Mortgage', () {
    test('toModel переносит суммы и условия кредита', () {
      final model = makeMortgage(
        accountId: 'a1',
        propertyValue: 800000000,
        initialLoanAmount: 500000000,
      ).toModel();

      expect(model.accountId, 'a1');
      expect(model.propertyValue, 800000000);
      expect(model.initialLoanAmount, 500000000);
      expect(model.interestRateBps, 1200);
      expect(model.remainingTermMonths, 120);
      expect(model.monthlyPayment, 5000000);
    });

    test('copyWith меняет стоимость и остаток срока', () {
      final original = makeMortgage(accountId: 'a1');

      final changed = original.copyWith(
        propertyValue: 900000000,
        remainingTermMonths: 100,
      );

      expect(changed.propertyValue, 900000000);
      expect(changed.remainingTermMonths, 100);
      expect(changed.accountId, original.accountId);
      expect(changed.initialLoanAmount, original.initialLoanAmount);
    });

    test('copyWith без аргументов сохраняет поля', () {
      final original = makeMortgage(accountId: 'a1');

      final same = original.copyWith();

      expect(same.id, original.id);
      expect(same.propertyValue, original.propertyValue);
      expect(same.monthlyPayment, original.monthlyPayment);
    });
  });
}