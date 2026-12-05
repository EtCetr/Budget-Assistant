import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';
import 'package:budget_assistant/features/year_in_review/domain/usecases/recalculate_yearly_aggregates_usecase.dart';
import '../../../helpers/fake_path_provider.dart';
import '../../../helpers/fake_yearly_aggregates_repository.dart';
import '../../../helpers/sqlite_probe.dart';

/// Этап 24: ветка ошибки пересчёта годовых итогов.
/// Изолят создаёт пустую файловую БД (миграции выполняются),
/// агрегация даёт нули, отказ записи кэша пробрасывается наружу.
void main() {
  final skip = sqliteSkipReason();

  test('отказ записи кэша пробрасывается', () async {
    final dir = installFakePaths();
    addTearDown(() => removeFakePaths(dir));

    final repo = FakeYearlyAggregatesRepository()
      ..error = Exception('db down');
    final useCase = RecalculateYearlyAggregatesUseCase(
      repository: repo,
      logger: Logger(level: Level.off),
    );

    await expectLater(
      useCase(userId: 'u1', year: 2026, baseCurrency: 'RUB'),
      throwsA(isA<Exception>()),
    );
    expect(Directory(dir.path).existsSync(), isTrue);
  }, skip: skip);
}