import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';
import 'package:budget_assistant/features/savings_goals/domain/entities/savings_goal_form_draft.dart';
import 'package:budget_assistant/features/savings_goals/domain/usecases/build_savings_goal_draft_usecase.dart';
import 'package:budget_assistant/features/savings_goals/domain/usecases/sort_goals_table_usecase.dart';
import '../../../helpers/fake_savings_goals_repository.dart';

/// Этап 24 (D24-159): List.sort сравнивает compare(list[0], list[1]),
/// поэтому порядок фикстур задаёт ветку компаратора.
/// Здесь [с дедлайном, без дедлайна] -> ветка bd == null.
void main() {
  late Logger logger;

  setUp(() {
    logger = Logger(level: Level.off);
  });

  test('цель с дедлайном выше цели без дедлайна', () {
    final withDeadline = makeGoal(
      id: 'g1',
      deadline: DateTime.utc(2026, 12, 31),
    );
    final without = makeGoal(id: 'g2');

    final r = SortGoalsTableUseCase(logger: logger)(
      goals: [withDeadline, without],
      field: GoalSortField.deadline,
      ascending: true,
    );

    expect(r.map((g) => g.id).toList(), ['g1', 'g2']);
  });

  test('черновик цели: JSON round-trip сохраняет поля формы', () {
    final draft = BuildSavingsGoalDraftUseCase(logger: logger)(
      goalId: 'g1',
      name: 'Отпуск',
      emoji: '🏖',
      targetAmountKopecks: 10000000,
      currency: 'RUB',
      deadline: DateTime.utc(2026, 12, 31),
      goalType: 'linked',
      linkedAccountId: 'a1',
      autoReminderEnabled: true,
      visibility: 'family',
      seedBalanceOnCreate: true,
      seedAmountKopecks: 50000,
    );

    final restored = SavingsGoalFormDraft.fromJson(draft.toJson());

    expect(restored.goalId, 'g1');
    expect(restored.name, 'Отпуск');
    expect(restored.emoji, '🏖');
    expect(restored.targetAmount, 10000000);
    expect(restored.goalType, 'linked');
    expect(restored.linkedAccountId, 'a1');
    expect(restored.visibility, 'family');
    expect(restored.seedAmountKopecks, 50000);
    expect(restored.autoReminderEnabled, isTrue);
  });
}