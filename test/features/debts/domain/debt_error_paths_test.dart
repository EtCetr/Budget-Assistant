import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:budget_assistant/features/debts/domain/entities/debt_form_draft.dart';
import 'package:budget_assistant/features/debts/domain/usecases/mark_debts_as_ex_member_usecase.dart';
import 'package:budget_assistant/features/debts/domain/usecases/validate_debt_form_usecase.dart';
import '../../../helpers/fake_debts_repository.dart';

class _MockDraft extends Mock implements DebtFormDraft {}

/// Этап 24 (D24-150): валидация долга и пометка ex-member пробрасывают отказ.
void main() {
  test('валидация формы: отказ чтения черновика пробрасывается', () {
    final draft = _MockDraft();
    when(() => draft.selectedMemberIds).thenThrow(Exception('bad draft'));

    expect(
      () => ValidateDebtFormUseCase()(draft),
      throwsA(isA<Exception>()),
    );
  });

  test('пометка ex-member: отказ репозитория пробрасывается', () async {
    final repo = FakeDebtsRepository()..error = Exception('db down');

    await expectLater(
      MarkDebtsAsExMemberUseCase(repository: repo)(memberUserId: 'u2'),
      throwsA(isA<Exception>()),
    );
  });
}