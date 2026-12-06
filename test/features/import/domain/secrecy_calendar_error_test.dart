import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';
import 'package:mocktail/mocktail.dart';
import 'package:budget_assistant/features/import/domain/entities/secrecy_candidate.dart';
import 'package:budget_assistant/features/import/domain/usecases/build_secrecy_calendar_usecase.dart';

class _MockCandidate extends Mock implements SecrecyCandidate {}

/// Этап 24: отказ чтения кандидата гасится — календарь пустой, экран жив.
void main() {
  test('битый кандидат даёт пустой календарь', () {
    final broken = _MockCandidate();
    when(() => broken.relatedHolidayId).thenThrow(Exception('bad candidate'));

    final days = BuildSecrecyCalendarUseCase(logger: Logger(level: Level.off))(
      year: 2026,
      month: 7,
      candidates: [broken],
      secrecyDaysBefore: 14,
    );

    expect(days, isEmpty);
  });
}