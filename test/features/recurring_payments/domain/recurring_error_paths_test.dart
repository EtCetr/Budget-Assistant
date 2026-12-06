import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';
import 'package:budget_assistant/core/database/app_database.dart';
import 'package:budget_assistant/features/recurring_payments/domain/usecases/add_recurring_payment_usecase.dart';
import 'package:budget_assistant/features/recurring_payments/domain/usecases/dismiss_all_candidates_usecase.dart';
import 'package:budget_assistant/features/recurring_payments/domain/usecases/restore_dismissed_candidates_usecase.dart';
import '../../../helpers/fake_recurring_repository.dart';
import '../../../helpers/sqlite_probe.dart';
import '../../../helpers/test_db.dart';

/// Этап 24 (D24-150): отказ репозитория регулярок пробрасывается.
/// Настройки — настоящий AppSettingsDao, чтобы отказ шёл именно от порта.
void main() {
  final skip = sqliteSkipReason();

  group('Отказы регулярных платежей (in-memory)', () {
    late AppDatabase db;
    late TestSeed seed;
    late FakeRecurringRepository repo;
    late Logger logger;

    setUp(() async {
      db = openTestDb();
      seed = TestSeed(db);
      await seed.user(kUserId);
      await db.appSettingsDao.getForUser(kUserId);
      repo = FakeRecurringRepository()..error = Exception('db down');
      logger = Logger(level: Level.off);
    });

    tearDown(() async {
      await db.close();
    });

    test('подтверждение кандидата: отказ пробрасывается', () async {
      await expectLater(
        AddRecurringPaymentUseCase(repository: repo, logger: logger)(
          makeRecurring(id: 'r1', userId: kUserId),
        ),
        throwsA(isA<Exception>()),
      );
    });

    test('отклонить все: отказ пробрасывается', () async {
      await expectLater(
        DismissAllCandidatesUseCase(
          repository: repo,
          settingsDao: db.appSettingsDao,
          logger: logger,
        )(kUserId),
        throwsA(isA<Exception>()),
      );
    });

    test('undo отклонения: отказ пробрасывается', () async {
      await expectLater(
        RestoreDismissedCandidatesUseCase(
          repository: repo,
          settingsDao: db.appSettingsDao,
          logger: logger,
        )(kUserId, [makeRecurring(id: 'r1', userId: kUserId)]),
        throwsA(isA<Exception>()),
      );
    });
  }, skip: skip);
}