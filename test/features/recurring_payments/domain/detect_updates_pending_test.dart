import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';
import 'package:budget_assistant/core/database/app_database.dart';
import 'package:budget_assistant/core/enums/transaction_enums.dart';
import 'package:budget_assistant/features/recurring_payments/data/datasources/recurring_detection_dao.dart';
import 'package:budget_assistant/features/recurring_payments/domain/entities/recurring_transaction.dart';
import 'package:budget_assistant/features/recurring_payments/domain/usecases/calculate_confidence_usecase.dart';
import 'package:budget_assistant/features/recurring_payments/domain/usecases/detect_recurring_payments_usecase.dart';
import '../../../helpers/fake_recurring_repository.dart';
import '../../../helpers/sqlite_probe.dart';
import '../../../helpers/test_db.dart';

/// Этап 24: повторный детект ОБНОВЛЯЕТ статистику pending-кандидата,
/// а не создаёт дубль (ТЗ 6.3.9.9, ключ user + normalized + bucket).
/// Даты — по календарным месяцам (D24-87).
///
/// Запись обновления в заглушке: ({int count, String id, String? status}).
void main() {
  final skip = sqliteSkipReason();

  test('pending-кандидат обновляется без вставки дубля', () async {
    final db = openTestDb();
    addTearDown(db.close);
    final seed = TestSeed(db);
    await seed.base();

    final repo = FakeRecurringRepository();
    final now = DateTime.now().toUtc();
    repo.rows['a1'] = RecurringTransaction(
      id: 'a1',
      userId: kUserId,
      merchantName: 'NETFLIX.COM',
      merchantNameNormalized: 'netflix com',
      averageAmount: 90000,
      averageAmountBucket: 100000,
      averageDayOfMonth: 10,
      occurrenceCount: 3,
      status: RecurringStatus.pendingConfirmation,
      createdAt: now,
      updatedAt: now,
    );

    final local = DateTime.now();
    for (var i = 0; i < 3; i++) {
      final base = DateTime(local.year, local.month - i, 1);
      final date = DateTime(base.year, base.month, i == 0 ? local.day : 15, 12);
      await db.into(db.transactions).insert(TransactionsCompanion.insert(
            id: 'n-$i',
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
      repository: repo,
      confidence: CalculateConfidenceUseCase(),
      logger: Logger(level: Level.off),
    );

    expect(await useCase(userId: kUserId), 1);
    expect(repo.rows.length, 1);
    expect(repo.statsUpdates, isNotEmpty);
    expect(repo.statsUpdates.last.id, 'a1');
    expect(repo.statsUpdates.last.count, 3);
    expect(repo.rows['a1']!.status, RecurringStatus.pendingConfirmation);
  }, skip: skip);
}