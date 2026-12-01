import 'package:flutter_test/flutter_test.dart';
import 'package:budget_assistant/features/transactions/domain/entities/split_position_draft.dart';
import 'package:budget_assistant/features/transactions/domain/usecases/validate_split_form_usecase.dart';

/// Этап 24: валидация формы разделения (ТЗ 6.3.15.7).
/// Минимум 2 позиции, все суммы > 0, у всех категория,
/// сумма позиций ТОЧНО равна сумме транзакции (копейки).
SplitPositionDraft _pos({
  String id = 'p1',
  int amount = 6000,
  String? categoryId = 'c1',
}) =>
    SplitPositionDraft(
      id: id,
      name: 'Позиция',
      amount: amount,
      categoryId: categoryId,
    );

void main() {
  late ValidateSplitFormUseCase useCase;

  setUp(() {
    useCase = ValidateSplitFormUseCase();
  });

  String? run(List<SplitPositionDraft> positions, {int total = 10000}) =>
      useCase(transactionAmountKopecks: total, positions: positions);

  test('меньше двух позиций отклоняется', () {
    expect(run([_pos()]), contains('минимум две позиции'));
    expect(run(const []), contains('минимум две позиции'));
  });

  test('нулевая сумма позиции отклоняется', () {
    final r = run([_pos(amount: 0), _pos(id: 'p2', amount: 10000)]);

    expect(r, contains('больше нуля'));
  });

  test('отрицательная сумма позиции отклоняется', () {
    final r = run([_pos(amount: -100), _pos(id: 'p2', amount: 10100)]);

    expect(r, contains('больше нуля'));
  });

  test('позиция без категории отклоняется', () {
    final r = run([_pos(categoryId: null), _pos(id: 'p2', amount: 4000)]);

    expect(r, contains('категорию'));
  });

  test('пустая категория отклоняется', () {
    final r = run([_pos(categoryId: ''), _pos(id: 'p2', amount: 4000)]);

    expect(r, contains('категорию'));
  });

  test('расхождение суммы с транзакцией отклоняется', () {
    final r = run([_pos(amount: 6000), _pos(id: 'p2', amount: 3999)]);

    expect(r, contains('не совпадает'));
  });

  test('ровно две позиции с точной суммой проходят', () {
    expect(run([_pos(amount: 6000), _pos(id: 'p2', amount: 4000)]), isNull);
  });

  test('три позиции с точной суммой проходят', () {
    expect(
      run([
        _pos(amount: 5000),
        _pos(id: 'p2', amount: 3000, categoryId: 'c2'),
        _pos(id: 'p3', amount: 2000, categoryId: 'c2'),
      ]),
      isNull,
    );
  });
}