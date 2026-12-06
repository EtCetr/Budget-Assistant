import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';
import 'package:mocktail/mocktail.dart';
import 'package:budget_assistant/features/year_in_review/domain/models/year_in_review_data.dart';
import 'package:budget_assistant/features/year_in_review/domain/usecases/check_year_in_review_availability_usecase.dart';
import 'package:budget_assistant/features/year_in_review/domain/usecases/recalculate_yearly_aggregates_usecase.dart';
import '../../../helpers/fake_yearly_aggregates_repository.dart';
import '../../../helpers/sqlite_probe.dart';
import '../../../helpers/test_db.dart';

class _MockRecalculate extends Mock
    implements RecalculateYearlyAggregatesUseCase {}

/// Этап 24 (D24-142): вызов БЕЗ now проверяет путь значения по умолчанию.
/// Результат зависит от календаря by design, поэтому проверяется тип,
/// а не конкретная дата.
void main() {
  final skip = sqliteSkipReason();

  test('без параметра now берётся текущее время и вызов не бросает', () async {
    final db = openTestDb();
    addTearDown(db.close);
    final seed = TestSeed(db);
    await seed.base();
    await db.appSettingsDao.getForUser(kUserId);

    final recalc = _MockRecalculate();
    when(() => recalc.call(
          userId: any(named: 'userId'),
          year: any(named: 'year'),
          baseCurrency: any(named: 'baseCurrency'),
          spaceId: any(named: 'spaceId'),
        )).thenAnswer(
      (_) async => const YearInReviewData(transactionCount: 3),
    );

    final useCase = CheckYearInReviewAvailabilityUseCase(
      repository: FakeYearlyAggregatesRepository(),
      recalculate: recalc,
      settingsDao: db.appSettingsDao,
      logger: Logger(level: Level.off),
    );

    expect(await useCase(kUserId), anyOf(isNull, isA<int>()));
  }, skip: skip);
}