import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';
import 'package:budget_assistant/features/calendar/domain/usecases/create_holiday_usecase.dart';
import 'package:budget_assistant/features/calendar/domain/usecases/delete_holiday_usecase.dart';
import 'package:budget_assistant/features/calendar/domain/usecases/toggle_holiday_usecase.dart';
import 'package:budget_assistant/features/calendar/domain/usecases/update_holiday_usecase.dart';
import '../../../helpers/fake_holidays_repository.dart';

/// Этап 24 (D24-150): отказ репозитория праздников пробрасывается.
/// Пресеты read-only проверяются отдельно (24.5b) — здесь только отказы.
void main() {
  late FakeHolidaysRepository repo;
  late Logger logger;

  setUp(() {
    repo = FakeHolidaysRepository()..error = Exception('db down');
    logger = Logger(level: Level.off);
  });

  test('создание праздника: отказ пробрасывается', () async {
    await expectLater(
      CreateHolidayUseCase(repository: repo, logger: logger)(
        CreateHolidayParams(
          userId: 'u1',
          name: 'День рождения',
          dateUtc: DateTime.utc(2026, 7, 15),
        ),
      ),
      throwsA(isA<Exception>()),
    );
  });

  test('обновление праздника: отказ пробрасывается', () async {
    await expectLater(
      UpdateHolidayUseCase(repository: repo, logger: logger)(
        makeHoliday(id: 'h1'),
      ),
      throwsA(isA<Exception>()),
    );
  });

  test('переключение праздника: отказ пробрасывается', () async {
    await expectLater(
      ToggleHolidayUseCase(repository: repo, logger: logger)('h1', false),
      throwsA(isA<Exception>()),
    );
  });

  test('удаление праздника: отказ пробрасывается', () async {
    await expectLater(
      DeleteHolidayUseCase(repository: repo, logger: logger)('h1'),
      throwsA(isA<Exception>()),
    );
  });
}