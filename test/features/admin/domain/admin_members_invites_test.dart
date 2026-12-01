import 'package:flutter_test/flutter_test.dart';
import 'package:budget_assistant/features/admin/domain/entities/admin_entities.dart';
import 'package:budget_assistant/features/admin/domain/usecases/invites_usecases.dart';
import 'package:budget_assistant/features/admin/domain/usecases/members_usecases.dart';
import '../../../helpers/fake_admin_repository.dart';

/// Этап 24: делегации управления участниками и приглашениями
/// (ТЗ 6.3.33). Права и guards проверяются в AdminRepositoryImpl,
/// здесь — проброс параметров и проброс ошибок.
void main() {
  late FakeAdminRepository repo;
  final target = makeMember(id: 'm2', userId: 'u2');
  final admin = makeMember(id: 'm1', userId: 'u1', role: MemberRole.admin);

  setUp(() {
    repo = FakeAdminRepository();
  });

  group('Участники', () {
    test('проверка доступа возвращает флаг репозитория', () async {
      repo.adminFlag = false;

      expect(await CheckAdminAccessUseCase(repo)('u1', 's1'), isFalse);
      expect(repo.calls, ['isAdmin']);
    });

    test('ошибка проверки доступа пробрасывается', () async {
      repo.error = Exception('db down');

      await expectLater(
        CheckAdminAccessUseCase(repo)('u1', 's1'),
        throwsA(isA<Exception>()),
      );
    });

    test('смена роли пробрасывает участника и новую роль', () async {
      await ChangeMemberRoleUseCase(repo)(
        spaceId: 's1',
        actorId: 'u1',
        target: target,
        newRole: MemberRole.admin,
      );

      expect(repo.roleChanges.single.memberId, 'm2');
      expect(repo.roleChanges.single.role, MemberRole.admin);
    });

    test('ошибка смены роли пробрасывается', () async {
      repo.error = Exception('Нельзя лишить прав последнего админа');

      await expectLater(
        ChangeMemberRoleUseCase(repo)(
          spaceId: 's1',
          actorId: 'u1',
          target: target,
          newRole: MemberRole.member,
        ),
        throwsA(isA<Exception>()),
      );
    });

    test('приостановка и возобновление делегируются', () async {
      await SuspendMemberUseCase(repo)(
        spaceId: 's1',
        actorId: 'u1',
        target: target,
      );
      await ResumeMemberUseCase(repo)(
        spaceId: 's1',
        actorId: 'u1',
        target: target,
      );

      expect(repo.suspended, ['m2']);
      expect(repo.resumed, ['m2']);
    });

    test('ошибка приостановки пробрасывается', () async {
      repo.error = Exception('Нельзя приостановить админа');

      await expectLater(
        SuspendMemberUseCase(repo)(
          spaceId: 's1',
          actorId: 'u1',
          target: admin,
        ),
        throwsA(isA<Exception>()),
      );
    });

    test('удаление участника делегируется', () async {
      await RemoveMemberUseCase(repo)(
        spaceId: 's1',
        actorId: 'u1',
        target: target,
      );

      expect(repo.removed, ['m2']);
    });

    test('передача роли пробрасывает обе стороны', () async {
      await TransferAdminRoleUseCase(repo)(
        spaceId: 's1',
        actorId: 'u1',
        from: admin,
        to: target,
      );

      expect(repo.transfers.single.from, 'm1');
      expect(repo.transfers.single.to, 'm2');
    });

    test('heartbeat пробрасывает пользователя и пространство', () async {
      await UpdateLastActiveAtUseCase(repo)('u1', 's1');

      expect(repo.heartbeats.single.userId, 'u1');
      expect(repo.heartbeats.single.spaceId, 's1');
    });

    test('напоминание участнику делегируется', () async {
      await SendReminderUseCase(repo)(
        spaceId: 's1',
        actorId: 'u1',
        target: target,
      );

      expect(repo.reminded, ['m2']);
    });

    test('расформирование делегируется', () async {
      await DissolveSpaceUseCase(repo)(spaceId: 's1', actorId: 'u1');

      expect(repo.dissolved, ['s1']);
    });

    test('ошибка расформирования пробрасывается', () async {
      repo.error = Exception('db down');

      await expectLater(
        DissolveSpaceUseCase(repo)(spaceId: 's1', actorId: 'u1'),
        throwsA(isA<Exception>()),
      );
    });
  });

  group('Приглашения', () {
    test('генерация возвращает приглашение и пробрасывает роль', () async {
      repo.generatedInvite = makeInvitation(id: 'i9', role: MemberRole.admin);

      final inv = await GenerateInviteUseCase(repo)(
        spaceId: 's1',
        actorId: 'u1',
        role: MemberRole.admin,
      );

      expect(inv.id, 'i9');
      expect(repo.inviteRoles, [MemberRole.admin]);
    });

    test('ошибка генерации пробрасывается', () async {
      repo.error = Exception('keystore down');

      await expectLater(
        GenerateInviteUseCase(repo)(
          spaceId: 's1',
          actorId: 'u1',
          role: MemberRole.member,
        ),
        throwsA(isA<Exception>()),
      );
    });

    test('отзыв приглашения делегируется', () async {
      await RevokeInviteUseCase(repo)(
        spaceId: 's1',
        actorId: 'u1',
        inviteId: 'i1',
      );

      expect(repo.revokedInvites, ['i1']);
    });

    test('принятие разбирает ссылку и передаёт bundle', () async {
      const bundle = InviteBundle(
        t: 'tok',
        s: 's1',
        e: 'enc-salt',
        r: 'admin',
        x: 1794942264000,
      );
      repo.acceptedSpaceId = 's1';

      final spaceId = await AcceptInvitationUseCase(repo)(
        linkToken: bundle.toLinkToken(),
        userId: 'u2',
      );

      expect(spaceId, 's1');
      expect(repo.acceptedBundles.single, bundle);
    });

    test('битая ссылка отклоняется до обращения к репозиторию', () async {
      await expectLater(
        AcceptInvitationUseCase(repo)(
          linkToken: 'не-base64!!!',
          userId: 'u2',
        ),
        throwsA(isA<AdminFailure>()),
      );
      expect(repo.acceptedBundles, isEmpty);
    });
  });
}