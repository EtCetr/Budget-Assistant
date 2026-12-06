import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';
import 'package:mocktail/mocktail.dart';
import 'package:budget_assistant/features/reminders/domain/ports/reminders_scheduler_port.dart';
import 'package:budget_assistant/features/reminders/domain/usecases/get_next_occurrences_usecase.dart';
import 'package:budget_assistant/features/reminders/domain/usecases/schedule_reminders_usecase.dart';
import 'package:budget_assistant/features/reminders/domain/usecases/snooze_reminder_usecase.dart';
import 'package:budget_assistant/features/reminders/domain/usecases/undo_complete_reminder_usecase.dart';
import 'package:budget_assistant/features/reminders/domain/usecases/update_reminder_usecase.dart';
import '../../../helpers/fake_reminders_repository.dart';
import '../../../helpers/fake_reminders_scheduler.dart';

class _MockScheduler extends Mock implements ScheduleRemindersUseCase {}

class _MockPort extends Mock implements RemindersSchedulerPort {}

class _MockOccurrences extends Mock implements GetNextOccurrencesUseCase {}

/// Этап 24 (D24-153): отказы CRUD напоминаний пробрасываются,
/// а отказ планирования ОДНОГО напоминания не ломает остальные.
void main() {
  setUpAll(() {
    registerFallbackValue(makeReminder(id: 'fb'));
    registerFallbackValue(<DateTime>[]);
    registerFallbackValue(DateTime.utc(2026));
  });

  late FakeRemindersRepository repo;
  late _MockScheduler scheduler;
  late FakeRemindersScheduler port;
  late Logger logger;

  setUp(() {
    repo = FakeRemindersRepository()..error = Exception('db down');
    scheduler = _MockScheduler();
    port = FakeRemindersScheduler();
    logger = Logger(level: Level.off);
  });

  test('правка: отказ репозитория пробрасывается', () async {
    await expectLater(
      UpdateReminderUseCase(
        repository: repo,
        scheduler: scheduler,
        port: port,
        logger: logger,
      )(makeReminder(id: 'r1')),
      throwsA(isA<Exception>()),
    );
  });

  test('отмена завершения: отказ репозитория пробрасывается', () async {
    await expectLater(
      UndoCompleteReminderUseCase(
        repository: repo,
        scheduler: scheduler,
        port: port,
        logger: logger,
      )('r1'),
      throwsA(isA<Exception>()),
    );
  });

  test('откладывание: отказ репозитория пробрасывается', () async {
    await expectLater(
      SnoozeReminderUseCase(
        repository: repo,
        scheduler: scheduler,
        port: port,
        logger: logger,
      )(
        reminderId: 'r1',
        newRemindAtUtc: DateTime.utc(2026, 7, 20, 10),
      ),
      throwsA(isA<Exception>()),
    );
  });

  test('отказ планирования одного напоминания не ломает остальные', () async {
    final healthy = FakeRemindersRepository();
    healthy.reminders['r1'] = makeReminder(id: 'r1');
    healthy.reminders['r2'] = makeReminder(id: 'r2');

    final failingPort = _MockPort();
    when(() => failingPort.ensureReady()).thenAnswer((_) async {});
    when(() => failingPort.scheduleReminder(any(), any()))
        .thenThrow(Exception('alarm manager down'));

    final occurrences = _MockOccurrences();
    when(() => occurrences(
          startUtc: any(named: 'startUtc'),
          rrule: any(named: 'rrule'),
          afterUtc: any(named: 'afterUtc'),
          count: any(named: 'count'),
        )).thenReturn([DateTime.utc(2026, 7, 16, 10)]);

    await ScheduleRemindersUseCase(
      repository: healthy,
      scheduler: failingPort,
      nextOccurrences: occurrences,
      logger: logger,
    )('u1');

    verify(() => failingPort.scheduleReminder(any(), any())).called(2);
  });
}