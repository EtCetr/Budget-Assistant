import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';
import 'package:budget_assistant/core/database/app_database.dart';
import 'package:budget_assistant/features/spaces/domain/usecases/attach_personal_transactions_usecase.dart';
import 'package:budget_assistant/features/spaces/domain/usecases/leave_space_usecase.dart';
import 'package:budget_assistant/features/spaces/domain/usecases/set_personal_share_usecase.dart';
import '../../../helpers/fake_spaces_repository.dart';
import '../../../helpers/sqlite_probe.dart';
import '../../../helpers/test_db.dart';

/// Этап 24: ветки ошибок пространств.
/// countPersonal гасит отказ (диалог покажет 0), остальные пробрасывают.
void main() {
  final skip = sqliteSkipReason();

  group('Ошибки пространств (in-memory)', () {
    late AppDatabase db;
    late TestSeed seed;
    late FakeSpacesRepository repo;
    late SetPersonalShareUseCase share;

    setUp(() async {
      db = openTestDb();
      seed = TestSeed(db);
      await seed.base();
      repo = FakeSpacesRepository();
      final logger = Logger(level: Level.off);
      share = SetPersonalShareUseCase(
        db: db,
        attach: AttachPersonalTransactionsUseCase(
          repository: repo,
          logger: logger,
        ),
        logger: logger,
      );
    });

    tearDown(() async {
      await db.close();
    });

    Future<void> drop(String table) async {
      await db.customStatement('PRAGMA foreign_keys = OFF');
      await db.customStatement('DROP TABLE IF EXISTS $table');
    }

    test('evaluate выхода: отказ БД пробрасывается', () async {
      await drop('memberships');

      await expectLater(
        LeaveSpaceUseCase(db: db)
            .evaluate(userId: kUserId, spaceId: kSpaceId),
        throwsA(isA<Object>()),
      );
    });

    test('действие выхода: отказ БД пробрасывается', () async {
      await drop('memberships');

      await expectLater(
        LeaveSpaceUseCase(db: db)
            .simpleLeave(userId: kUserId, spaceId: kSpaceId),
        throwsA(isA<Object>()),
      );
    });

    test('countPersonal гасит отказ и возвращает 0', () async {
      await drop('transactions');

      expect(await share.countPersonal(userId: kUserId), 0);
    });

    test('отказ присоединения личных операций пробрасывается', () async {
      repo.error = Exception('db down');

      await expectLater(
        share(userId: kUserId, spaceId: kSpaceId, enabled: true),
        throwsA(isA<Exception>()),
      );
    });
  }, skip: skip);
}