import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';
import 'package:budget_assistant/features/spaces/domain/usecases/attach_personal_transactions_usecase.dart';
import 'package:budget_assistant/features/spaces/domain/usecases/set_personal_share_usecase.dart';
import '../../../helpers/fake_spaces_repository.dart';
import '../../../helpers/sqlite_probe.dart';
import '../../../helpers/test_db.dart';

/// Этап 24: ветка ПРИСОЕДИНЕНИЯ пишет last_attached_at.
/// Прошлые тесты шли с performAttach: false и эту строку не задевали.
void main() {
  final skip = sqliteSkipReason();

  test('включение с присоединением ставит дату подключения', () async {
    final db = openTestDb();
    addTearDown(db.close);
    final seed = TestSeed(db);
    await seed.base();
    await seed.tx(id: 'p1', amountKopecks: 10000, categoryId: 'c1');
    await seed.tx(id: 'p2', amountKopecks: 20000, categoryId: 'c1');

    final logger = Logger(level: Level.off);
    final useCase = SetPersonalShareUseCase(
      db: db,
      attach: AttachPersonalTransactionsUseCase(
        repository: FakeSpacesRepository(),
        logger: logger,
      ),
      logger: logger,
    );

    await useCase(userId: kUserId, spaceId: kSpaceId, enabled: true);

    final rows = await db.customSelect(
      'SELECT last_attached_at AS at FROM personal_share_flags '
      'WHERE user_id = ? AND space_id = ?',
      variables: [
        Variable.withString(kUserId),
        Variable.withString(kSpaceId),
      ],
    ).get();

    expect(rows.length, 1);
    expect(rows.first.readNullable<DateTime>('at'), isNotNull);
  }, skip: skip);
}