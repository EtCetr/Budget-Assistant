import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';
import 'package:mocktail/mocktail.dart';
import 'package:budget_assistant/features/calendar/data/datasources/calendar_dao.dart';
import 'package:budget_assistant/features/calendar/domain/entities/forecast_cache_entry.dart';
import 'package:budget_assistant/features/calendar/domain/repositories/forecast_cache_repository.dart';
import 'package:budget_assistant/features/calendar/domain/usecases/get_free_day_streak_usecase.dart';
import 'package:budget_assistant/features/calendar/domain/usecases/recalculate_forecast_cache_usecase.dart';

class _MockCalendarDao extends Mock implements CalendarDao {}

class _MockForecastRepo extends Mock implements ForecastCacheRepository {}

/// Этап 24: отказы календаря пробрасываются — UI покажет ошибку с Retry.
void main() {
  setUpAll(() {
    registerFallbackValue(DateTime.utc(2026));
    registerFallbackValue(<ForecastCacheEntry>[]);
  });

  test('streak: отказ DAO пробрасывается', () async {
    final dao = _MockCalendarDao();
    when(() => dao.getExpenseTotalsByDay(
          userId: any(named: 'userId'),
          spaceId: any(named: 'spaceId'),
          startUtc: any(named: 'startUtc'),
          endUtc: any(named: 'endUtc'),
        )).thenThrow(Exception('db down'));

    await expectLater(
      GetFreeDayStreakUseCase(dao: dao, logger: Logger(level: Level.off))(
        userId: 'u1',
        fromDay: DateTime.utc(2026, 7, 15),
      ),
      throwsA(isA<Exception>()),
    );
  });

  test('пересчёт кэша прогноза: отказ записи пробрасывается', () async {
    final repo = _MockForecastRepo();
    when(() => repo.replaceMonth(
          userId: any(named: 'userId'),
          spaceId: any(named: 'spaceId'),
          monthYear: any(named: 'monthYear'),
          entries: any(named: 'entries'),
        )).thenThrow(Exception('db down'));

    await expectLater(
      RecalculateForecastCacheUseCase(
        repository: repo,
        logger: Logger(level: Level.off),
      )(
        userId: 'u1',
        monthKey: '2026-07',
        events: [
          ForecastEventDto(
            dateUtc: DateTime.utc(2026, 7, 20),
            amountKopecks: 10000,
            categoryId: 'c1',
            isExpense: true,
          ),
        ],
      ),
      throwsA(isA<Exception>()),
    );
  });
}