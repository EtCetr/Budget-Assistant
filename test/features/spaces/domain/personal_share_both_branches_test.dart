import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';
import 'package:budget_assistant/features/spaces/domain/usecases/attach_personal_transactions_usecase.dart';
import 'package:budget_assistant/features/spaces/domain/usecases/set_personal_share_usecase.dart';
import '../../../helpers/fake_spaces_repository.dart';
import '../../../helpers/sqlite_probe.dart';
import '../../../helpers/test_db.dart';

/// Этап 24: включение пишет last_attached_at, выключение — не трогает.
void main() {
  final skip = sqliteSkipReason();

  test('обе ветки флага подключения личных операций', () async {
    final db = openTestDb();
    addTearDown(db.close);
    final seed = TestSeed(db);
    await seed.base();
    final logger = Logger(level: Level.off);
    final useCase = SetPersonalShareUseCase(
      db: db,
      attach: AttachPersonalTransactionsUseCase(
        repository: FakeSpacesRepository(),
        logger: logger,
      ),
      logger: logger,
    );

    Future<DateTime?> stamp() async {
      final rows = await db.customSelect(
        'SELECT last_attached_at AS at FROM personal_share_flags '
        'WHERE user_id = ? AND space_id = ?',
        variables: [
          Variable.withString(kUserId),
          Variable.withString(kSpaceId),
        ],
      ).get();
      return rows.isEmpty ? null : rows.first.readNullable<DateTime>('at');
    }

    await useCase(
      userId: kUserId,
      spaceId: kSpaceId,
      enabled: true,
      performAttach: false,
    );
    final afterOn = await stamp();
    expect(afterOn, isNotNull);

    await useCase(
      userId: kUserId,
      spaceId: kSpaceId,
      enabled: false,
      performAttach: false,
    );
    expect(await stamp(), afterOn);
  }, skip: skip);
}