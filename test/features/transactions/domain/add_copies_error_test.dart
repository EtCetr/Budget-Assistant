import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';
import 'package:budget_assistant/features/transactions/domain/usecases/add_transaction_copies_usecase.dart';
import '../../../helpers/sqlite_probe.dart';
import '../../../helpers/test_db.dart';

/// Этап 24: отказ БД при создании копий пробрасывается — вызывающий
/// UseCase решает, отменять ли основную операцию.
void main() {
  final skip = sqliteSkipReason();

  test('отказ БД при создании копий пробрасывается', () async {
    final db = openTestDb();
    addTearDown(db.close);
    final seed = TestSeed(db);
    await seed.base();
    await db.customStatement('PRAGMA foreign_keys = OFF');
    await db.customStatement('DROP TABLE IF EXISTS transactions');

    await expectLater(
      AddTransactionCopiesUseCase(db: db, logger: Logger(level: Level.off))(
        transactionId: 't1',
        spaceIds: [kSpaceId],
        userId: kUserId,
      ),
      throwsA(isA<Object>()),
    );
  }, skip: skip);
}