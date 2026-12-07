import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';
import 'package:budget_assistant/features/import/domain/entities/parsed_row.dart';
import 'package:budget_assistant/features/import/domain/usecases/detect_gift_candidate_usecase.dart';
import '../../../helpers/sqlite_probe.dart';
import '../../../helpers/test_db.dart';

/// Этап 24: англоязычная категория «Present» даёт вес подарка.
/// Покрывает третью ветку условия (подар / gift / present).
void main() {
  final skip = sqliteSkipReason();

  test('категория Present даёт 0.5', () async {
    final db = openTestDb();
    addTearDown(db.close);
    final seed = TestSeed(db);
    await seed.base();

    final c = await DetectGiftCandidateUseCase(
      logger: Logger(level: Level.off),
    )(
      row: ParsedRow(
        rowIndex: 0,
        date: DateTime.utc(2026, 7, 13, 12),
        amountKopecks: -500000,
        merchantName: 'Магазин',
        bankCategory: 'Present',
      ),
      db: db,
    );

    expect(c, closeTo(0.5, 0.001));
  }, skip: skip);
}