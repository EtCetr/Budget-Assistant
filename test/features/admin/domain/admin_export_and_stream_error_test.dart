import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:budget_assistant/features/admin/data/daos/admin_dao.dart';
import 'package:budget_assistant/features/admin/domain/usecases/audit_log_usecases.dart';
import 'package:budget_assistant/features/admin/domain/usecases/dashboard_usecases.dart';
import 'package:budget_assistant/features/admin/domain/usecases/invites_usecases.dart';
import '../../../helpers/fake_admin_repository.dart';

class _MockAdminDao extends Mock implements AdminDao {}

/// Этап 24: отказ чтения журнала, отзыва инвайта и стрима алертов.
/// GetCriticalAlerts.call не async: заглушка бросает СИНХРОННО,
/// поэтому проверка через замыкание (D24-88).
void main() {
  test('экспорт журнала: отказ DAO пробрасывается', () async {
    final dao = _MockAdminDao();
    when(() => dao.watchAuditFiltered(
          any(),
          since: any(named: 'since'),
          actionTypes: any(named: 'actionTypes'),
        )).thenThrow(Exception('db down'));

    await expectLater(
      ExportAuditLogUseCase(dao: dao, names: GetUserNameUseCase(dao))(
        spaceId: 's1',
      ),
      throwsA(isA<Exception>()),
    );
  });

  test('отзыв приглашения: отказ репозитория пробрасывается', () async {
    final repo = FakeAdminRepository()..error = Exception('db down');

    await expectLater(
      RevokeInviteUseCase(repo)(
        spaceId: 's1',
        actorId: 'u1',
        inviteId: 'i1',
      ),
      throwsA(isA<Exception>()),
    );
  });

  test('критические алерты: отказ чтения участников пробрасывается', () {
    final repo = FakeAdminRepository()..error = Exception('db down');

    expect(
      () => GetCriticalAlertsUseCase(repo)('s1'),
      throwsA(isA<Exception>()),
    );
  });
}