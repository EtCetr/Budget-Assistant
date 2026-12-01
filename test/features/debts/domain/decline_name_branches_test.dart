import 'package:flutter_test/flutter_test.dart';
import 'package:budget_assistant/features/debts/domain/usecases/decline_name_usecase.dart';

/// Этап 24: ветки правил склонения в дательный падеж (D13, вариант «а»).
/// Проверяются правила КОДА, а не идеальная грамматика (D24-28).
/// Любое сомнение -> success=false, UI предложит ручной ввод.
void main() {
  late DeclineNameUseCase useCase;

  setUp(() {
    useCase = DeclineNameUseCase();
  });

  test('пустая строка не склоняется', () {
    final r = useCase('   ');

    expect(r.success, isFalse);
    expect(r.dative, '   ');
  });

  test('фамилия на -ский', () {
    final r = useCase('Достоевский');

    expect(r.success, isTrue);
    expect(r.dative, 'Достоевскому');
  });

  test('фамилия на -ская', () {
    final r = useCase('Достоевская');

    expect(r.success, isTrue);
    expect(r.dative, 'Достоевской');
  });

  test('женское имя из списка на -ина', () {
    final r = useCase('Ирина');

    expect(r.success, isTrue);
    expect(r.dative, 'Ирине');
  });

  test('слово на -ина вне списка имён склоняется как фамилия', () {
    final r = useCase('Мальвина');

    expect(r.success, isTrue);
    expect(r.dative, 'Мальвиной');
  });

  test('имя на -ья', () {
    final r = useCase('Марья');

    expect(r.success, isTrue);
    expect(r.dative, 'Марье');
  });

  test('имя на -я', () {
    final r = useCase('Соня');

    expect(r.success, isTrue);
    expect(r.dative, 'Соне');
  });

  test('имя на -а', () {
    final r = useCase('Анна');

    expect(r.success, isTrue);
    expect(r.dative, 'Анне');
  });

  test('имя на -й', () {
    final r = useCase('Андрей');

    expect(r.success, isTrue);
    expect(r.dative, 'Андрею');
  });

  test('мужское имя на мягкий знак', () {
    final r = useCase('Игорь');

    expect(r.success, isTrue);
    expect(r.dative, 'Игорю');
  });

  test('женское имя на мягкий знак не изменяется', () {
    final r = useCase('Любовь');

    expect(r.success, isTrue);
    expect(r.dative, 'Любовь');
  });

  test('незнакомое слово на мягкий знак требует ручного ввода', () {
    final r = useCase('Соль');

    expect(r.success, isFalse);
    expect(r.dative, 'Соль');
  });

  test('многословное ФИО склоняется по словам', () {
    final r = useCase('Ирина Достоевская');

    expect(r.success, isTrue);
    expect(r.dative, 'Ирине Достоевской');
  });
}