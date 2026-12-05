import 'package:flutter_test/flutter_test.dart';
import 'package:budget_assistant/features/reminders/domain/entities/reminder.dart';
import '../../../helpers/fake_reminders_repository.dart';

/// Этап 24: скоуп и просрочка напоминания (ТОМ 2 §16.1).
/// Расширение ReminderX требует прямого импорта объявителя (D24-49).
void main() {
  final now = DateTime.utc(2026, 7, 15, 12);

  test('личное напоминание без пространства', () {
    final r = makeReminder(id: 'r1');

    expect(r.isPersonal, isTrue);
    expect(r.isFamily, isFalse);
  });

  test('семейное напоминание с пространством', () {
    final r = makeReminder(id: 'r1', spaceId: 's1');

    expect(r.isPersonal, isFalse);
    expect(r.isFamily, isTrue);
  });

  test('просрочка только у незавершённого напоминания', () {
    final past = makeReminder(
      id: 'r1',
      remindAt: now.subtract(const Duration(hours: 1)),
    );
    final done = makeReminder(
      id: 'r2',
      remindAt: now.subtract(const Duration(hours: 1)),
      isCompleted: true,
    );
    final future = makeReminder(
      id: 'r3',
      remindAt: now.add(const Duration(hours: 1)),
    );

    expect(past.isOverdueAt(now), isTrue);
    expect(done.isOverdueAt(now), isFalse);
    expect(future.isOverdueAt(now), isFalse);
  });
}