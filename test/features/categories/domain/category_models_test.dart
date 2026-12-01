import 'package:flutter_test/flutter_test.dart';
import 'package:budget_assistant/features/categories/domain/entities/category.dart';
import 'package:budget_assistant/features/categories/domain/entities/category_rule.dart';
import '../../../helpers/fake_category_repository.dart';

/// Этап 24: маппинг доменных категорий в модели и обратно.
/// Category / CategoryRule — ручные классы без оператора ==,
/// поэтому round-trip проверяется по полям, а не по равенству объектов.
void main() {
  group('Category <-> CategoryModel', () {
    test('round-trip сохраняет ключевые поля', () {
      final original = makeCategory(
        id: 'c1',
        name: 'Продукты',
        type: 'expense',
        parentId: 'root',
      );

      final restored = Category.fromModel(original.toModel());

      expect(restored.id, original.id);
      expect(restored.userId, original.userId);
      expect(restored.name, original.name);
      expect(restored.type, original.type);
      expect(restored.parentId, original.parentId);
      expect(restored.createdAt, original.createdAt);
      expect(restored.updatedAt, original.updatedAt);
    });

    test('toModel переносит оформление и признак системы', () {
      final original = makeCategory(id: 'c1').copyWith(
        iconEmoji: '🛒',
        colorHex: '#FF0000',
        isPinnedForCashback: true,
        isSystem: true,
        sortOrder: 7,
      );

      final model = original.toModel();

      expect(model.iconEmoji, '🛒');
      expect(model.colorHex, '#FF0000');
      expect(model.isPinnedForCashback, isTrue);
      expect(model.isSystem, isTrue);
      expect(model.sortOrder, 7);
    });

    test('copyWith меняет только переданные поля', () {
      final original = makeCategory(id: 'c1', name: 'Продукты');

      final changed = original.copyWith(name: 'Еда', sortOrder: 3);

      expect(changed.name, 'Еда');
      expect(changed.sortOrder, 3);
      expect(changed.id, original.id);
      expect(changed.type, original.type);
      expect(changed.userId, original.userId);
    });

    test('copyWith без аргументов сохраняет все поля', () {
      final original = makeCategory(id: 'c1').copyWith(isPinnedForCashback: true);

      final same = original.copyWith();

      expect(same.id, original.id);
      expect(same.name, original.name);
      expect(same.isPinnedForCashback, original.isPinnedForCashback);
    });
  });

  group('CategoryRule <-> CategoryRuleModel', () {
    test('round-trip сохраняет ключевые поля', () {
      final original = makeRule(
        id: 'r1',
        bankName: 'Т-Банк',
        triggerString: 'перекрёсток',
        targetCategoryId: 'c1',
      );

      final restored = CategoryRule.fromModel(original.toModel());

      expect(restored.id, original.id);
      expect(restored.userId, original.userId);
      expect(restored.bankName, original.bankName);
      expect(restored.triggerString, original.triggerString);
      expect(restored.targetCategoryId, original.targetCategoryId);
      expect(restored.createdAt, original.createdAt);
    });

    test('toModel переносит пространство', () {
      final model = makeRule(id: 'r1', spaceId: 's1').toModel();

      expect(model.spaceId, 's1');
    });

    test('copyWith меняет триггер и банк', () {
      final original = makeRule(id: 'r1');

      final changed = original.copyWith(
        triggerString: 'пятёрочка',
        bankName: 'Сбер',
      );

      expect(changed.triggerString, 'пятёрочка');
      expect(changed.bankName, 'Сбер');
      expect(changed.id, original.id);
      expect(changed.targetCategoryId, original.targetCategoryId);
    });
  });
}