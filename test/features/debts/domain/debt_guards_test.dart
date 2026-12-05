import 'package:flutter_test/flutter_test.dart';
import 'package:budget_assistant/features/debts/domain/entities/debt.dart';
import 'package:budget_assistant/features/debts/domain/usecases/delete_debt_usecase.dart';
import 'package:budget_assistant/features/debts/domain/usecases/extend_debt_due_date_usecase.dart';
import 'package:budget_assistant/features/debts/domain/usecases/resolve_debt_usecase.dart';
import 'package:budget_assistant/features/debts/domain/usecases/update_debt_usecase.dart';
import '../../../helpers/fake_debts_repository.dart';

/// Этап 24: guards долгов (ТЗ 6.3.13.9) — редактировать, продлевать,
/// удалять и закрывать может только создатель записи.
void main() {
  late FakeDebtsRepository repo;
  final mine = makeDebt(id: 'd1', createdBy: 'u1');

  setUp(() {
    repo = FakeDebtsRepository();
    repo.debts['d1'] = mine;
  });

  group('Правка', () {
    test('долг не найден — StateError', () async {
      await expectLater(
        UpdateDebtUseCase(repository: repo)(
          debt: makeDebt(id: 'missing', createdBy: 'u1'),
          actorUserId: 'u1',
        ),
        throwsA(isA<StateError>()),
      );
    });

    test('не создатель — StateError без записи', () async {
      await expectLater(
        UpdateDebtUseCase(repository: repo)(
          debt: mine.copyWith(amount: 200000),
          actorUserId: 'u2',
        ),
        throwsA(isA<StateError>()),
      );
      expect(repo.debts['d1']!.amount, 100000);
    });

    test('отказ репозитория пробрасывается', () async {
      repo.error = Exception('db down');

      await expectLater(
        UpdateDebtUseCase(repository: repo)(debt: mine, actorUserId: 'u1'),
        throwsA(isA<Exception>()),
      );
    });
  });

  group('Продление срока', () {
    final newDue = DateTime.utc(2026, 12, 31);

    test('долг не найден — StateError', () async {
      await expectLater(
        ExtendDebtDueDateUseCase(repository: repo)(
          debtId: 'missing',
          newDueDateUtc: newDue,
          actorUserId: 'u1',
        ),
        throwsA(isA<StateError>()),
      );
    });

    test('не создатель — StateError без записи', () async {
      await expectLater(
        ExtendDebtDueDateUseCase(repository: repo)(
          debtId: 'd1',
          newDueDateUtc: newDue,
          actorUserId: 'u2',
        ),
        throwsA(isA<StateError>()),
      );
      expect(repo.extensions, isEmpty);
    });

    test('отказ репозитория пробрасывается', () async {
      repo.error = Exception('db down');

      await expectLater(
        ExtendDebtDueDateUseCase(repository: repo)(
          debtId: 'd1',
          newDueDateUtc: newDue,
          actorUserId: 'u1',
        ),
        throwsA(isA<Exception>()),
      );
    });
  });

  group('Удаление и закрытие', () {
    test('удаление отсутствующего долга — StateError', () async {
      await expectLater(
        DeleteDebtUseCase(repository: repo)(debtId: 'missing', actorUserId: 'u1'),
        throwsA(isA<StateError>()),
      );
    });

    test('закрытие отсутствующего долга — StateError', () async {
      await expectLater(
        ResolveDebtUseCase(repository: repo)(
          debtId: 'missing',
          status: DebtResolutionStatus.forgiven,
          actorUserId: 'u1',
        ),
        throwsA(isA<StateError>()),
      );
    });
  });

  test('isResolved отличает закрытый долг от прощённого и активного', () {
    expect(mine.isResolved, isFalse);
    expect(
      mine.copyWith(resolutionStatus: DebtResolutionStatus.resolved).isResolved,
      isTrue,
    );
    expect(
      mine.copyWith(resolutionStatus: DebtResolutionStatus.forgiven).isResolved,
      isFalse,
    );
  });
}