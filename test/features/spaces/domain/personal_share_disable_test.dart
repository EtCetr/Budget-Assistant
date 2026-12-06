import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';
import 'package:budget_assistant/features/spaces/domain/usecases/attach_personal_transactions_usecase.dart';
import 'package:budget_assistant/features/spaces/domain/usecases/set_personal_share_usecase.dart';
import '../../../helpers/fake_spaces_repository.dart';
import '../../../helpers/sqlite_probe.dart';
import '../../../helpers/test_db.dart';

/// Этап 24: выключение галки меняет только флаг — last_attached_at не пишется.
void main() {
  final skip = sqliteSkipReason();

  test('выключение не трогает дату присоединения', () async {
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

    await useCase(userId: kUserId, spaceId: kSpaceId, enabled: false);

    final rows = await db.customSelect(
      'SELECT last_attached_at AS at FROM personal_share_flags '
      'WHERE user_id = ? AND space_id = ?',
      variables: [
        Variable.withString(kUserId),
        Variable.withString(kSpaceId),
      ],
    ).get();

    expect(rows.length, 1);
    expect(rows.first.readNullable<DateTime>('at'), isNull);
  }, skip: skip);
}