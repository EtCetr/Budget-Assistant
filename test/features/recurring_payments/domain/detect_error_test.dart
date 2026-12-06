import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';
import 'package:budget_assistant/core/database/app_database.dart';
import 'package:budget_assistant/core/enums/transaction_enums.dart';
import 'package:budget_assistant/features/recurring_payments/data/datasources/recurring_detection_dao.dart';
import 'package:budget_assistant/features/recurring_payments/domain/usecases/calculate_confidence_usecase.dart';
import 'package:budget_assistant/features/recurring_payments/domain/usecases/detect_recurring_payments_usecase.dart';
import '../../../helpers/fake_recurring_repository.dart';
import '../../../helpers/sqlite_probe.dart';
import '../../../helpers/test_db.dart';

/// Этап 24: отказ репозитория после агрегации в изоляте пробрасывается.
/// Даты — по календарным месяцам (D24-87).
void main() {
  final skip = sqliteSkipReason();

  test('отказ поиска кандидата пробрасывается', () async {
    final db = openTestDb();
    addTearDown(db.close);
    final seed = TestSeed(db);
    await seed.base();

    final local = DateTime.now();
    for (var i = 0; i < 3; i++) {
      final base = DateTime(local.year, local.month - i, 1);
      final date = DateTime(base.year, base.month, i == 0 ? local.day : 15, 12);
      await db.into(db.transactions).insert(TransactionsCompanion.insert(
            id: 'e-$i',
            accountId: kAccountId,
            userId: kUserId,
            date: date,
            amount: 99900,
            type: TransactionType.expense,
            merchantName: const Value('NETFLIX.COM'),
            createdAt: date,
            updatedAt: date,
          ));
    }

    final useCase = DetectRecurringPaymentsUseCase(
      dao: RecurringDetectionDao(db),
      repository: FakeRecurringRepository()..error = Exception('db down'),
      confidence: CalculateConfidenceUseCase(),
      logger: Logger(level: Level.off),
    );

    await expectLater(
      useCase(userId: kUserId),
      throwsA(isA<Exception>()),
    );
  }, skip: skip);
}