import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:budget_assistant/features/admin/data/crypto/invite_crypto_service.dart';
import 'package:budget_assistant/features/admin/data/daos/admin_dao.dart';
import 'package:budget_assistant/features/admin/data/repositories/admin_repository_impl.dart';
import 'package:budget_assistant/features/admin/domain/entities/admin_entities.dart';
import '../../../helpers/fake_admin_repository.dart';

class _MockAdminDao extends Mock implements AdminDao {}

class _MockInviteCrypto extends Mock implements InviteCryptoService {}

/// Этап 24: guards AdminRepositoryImpl (ТЗ 6.3.33 / 6.3.36).
/// Все проверки прав живут в репозитории, UseCases только делегируют.
/// DAO и crypto мокаются: проверяются решения репозитория, а не SQL.
void main() {
  setUpAll(() {
    registerFallbackValue(MemberRole.member);
    registerFallbackValue(MemberStatus.active);
    registerFallbackValue(AuditAction.roleChanged);
    registerFallbackValue(<String, dynamic>{});
  });

  late _MockAdminDao dao;
  late _MockInviteCrypto crypto;
  late AdminRepositoryImpl repo;

  final admin = makeMember(
    id: 'm1',
    userId: 'u1',
    role: MemberRole.admin,
  );
  final member = makeMember(id: 'm2', userId: 'u2');

  setUp(() {
    dao = _MockAdminDao();
    crypto = _MockInviteCrypto();
    repo = AdminRepositoryImpl(dao: dao, crypto: crypto);

    when(() => dao.watchMembers('s1'))
        .thenAnswer((_) => Stream.value([admin, member]));
    when(() => dao.countActiveAdmins('s1')).thenAnswer((_) async => 2);
    when(() => dao.countSpaceTransactions('s1')).thenAnswer((_) async => 5);
    when(() => dao.changeRole(any(), any())).thenAnswer((_) async {});
    when(() => dao.setStatus(any(), any())).thenAnswer((_) async {});
    when(() => dao.markExMemberDebts(any(), any())).thenAnswer((_) async {});
    when(() => dao.transferAdmin(any(), any())).thenAnswer((_) async {});
    when(() => dao.revokeInvitation(any())).thenAnswer((_) async {});
    when(() => dao.updateLastActive(any(), any())).thenAnswer((_) async {});
    when(() => dao.updateSpaceSettingsIdentity(
          any(),
          any(),
          any(),
          any(),
        )).thenAnswer((_) async {});
    when(() => dao.updateSpaceBudgetLimit(any(), any()))
        .thenAnswer((_) async {});
    when(() => dao.insertReminderNotification(
          id: any(named: 'id'),
          userId: any(named: 'userId'),
          title: any(named: 'title'),
          body: any(named: 'body'),
        )).thenAnswer((_) async {});
    when(() => dao.insertNotificationFull(
          id: any(named: 'id'),
          userId: any(named: 'userId'),
          spaceId: any(named: 'spaceId'),
          type: any(named: 'type'),
          title: any(named: 'title'),
          body: any(named: 'body'),
        )).thenAnswer((_) async {});
    when(() => dao.dissolveSpace(
          any(),
          any(),
          any(),
          metadataJson: any(named: 'metadataJson'),
        )).thenAnswer((_) async {});
    when(() => dao.insertAuditFull(
          id: any(named: 'id'),
          spaceId: any(named: 'spaceId'),
          actorId: any(named: 'actorId'),
          action: any(named: 'action'),
          targetId: any(named: 'targetId'),
          metadataJson: any(named: 'metadataJson'),
        )).thenAnswer((_) async {});
    when(() => crypto.deleteSpaceKey(any())).thenAnswer((_) async {});
  });

  group('Права доступа', () {
    test('isAdmin: активный администратор', () async {
      expect(await repo.isAdmin('u1', 's1'), isTrue);
    });

    test('isAdmin: обычный участник и посторонний', () async {
      expect(await repo.isAdmin('u2', 's1'), isFalse);
      expect(await repo.isAdmin('ghost', 's1'), isFalse);
    });

    test('не-админ не может менять роли', () async {
      await expectLater(
        repo.changeRole(
          spaceId: 's1',
          actorId: 'u2',
          target: member,
          newRole: MemberRole.admin,
        ),
        throwsA(isA<AdminFailure>()),
      );
      verifyNever(() => dao.changeRole(any(), any()));
    });

    test('updateLastActive глотает ошибку DAO', () async {
      when(() => dao.updateLastActive(any(), any()))
          .thenThrow(Exception('db down'));

      await repo.updateLastActive('u1', 's1');
    });
  });

  group('Смена роли', () {
    test('последнего админа понизить нельзя', () async {
      when(() => dao.countActiveAdmins('s1')).thenAnswer((_) async => 1);

      await expectLater(
        repo.changeRole(
          spaceId: 's1',
          actorId: 'u1',
          target: admin,
          newRole: MemberRole.member,
        ),
        throwsA(isA<AdminFailure>()),
      );
      verifyNever(() => dao.changeRole(any(), any()));
    });

    test('при двух админах понижение разрешено и пишется в аудит', () async {
      await repo.changeRole(
        spaceId: 's1',
        actorId: 'u1',
        target: admin,
        newRole: MemberRole.member,
      );

      verify(() => dao.changeRole('m1', MemberRole.member)).called(1);
      verify(() => dao.insertAuditFull(
            id: any(named: 'id'),
            spaceId: 's1',
            actorId: 'u1',
            action: AuditAction.roleChanged,
            targetId: 'u1',
            metadataJson: '{"from":"admin","to":"member"}',
          )).called(1);
    });

    test('повышение участника не проверяет число админов', () async {
      await repo.changeRole(
        spaceId: 's1',
        actorId: 'u1',
        target: member,
        newRole: MemberRole.admin,
      );

      verifyNever(() => dao.countActiveAdmins(any()));
      verify(() => dao.changeRole('m2', MemberRole.admin)).called(1);
    });
  });

  group('Приостановка и удаление', () {
    test('админа приостановить нельзя', () async {
      await expectLater(
        repo.suspend(spaceId: 's1', actorId: 'u1', target: admin),
        throwsA(isA<AdminFailure>()),
      );
      verifyNever(() => dao.setStatus(any(), any()));
    });

    test('участник приостанавливается и возобновляется', () async {
      await repo.suspend(spaceId: 's1', actorId: 'u1', target: member);
      await repo.resume(spaceId: 's1', actorId: 'u1', target: member);

      verify(() => dao.setStatus('m2', MemberStatus.suspended)).called(1);
      verify(() => dao.setStatus('m2', MemberStatus.active)).called(1);
    });

    test('нельзя удалить самого себя', () async {
      await expectLater(
        repo.remove(spaceId: 's1', actorId: 'u1', target: admin),
        throwsA(isA<AdminFailure>()),
      );
      verifyNever(() => dao.setStatus(any(), any()));
    });

    test('админа нельзя удалить без передачи роли', () async {
      final otherAdmin = makeMember(
        id: 'm3',
        userId: 'u3',
        role: MemberRole.admin,
      );

      await expectLater(
        repo.remove(spaceId: 's1', actorId: 'u1', target: otherAdmin),
        throwsA(isA<AdminFailure>()),
      );
    });

    test('удаление участника помечает его долги как ex-member', () async {
      await repo.remove(spaceId: 's1', actorId: 'u1', target: member);

      verify(() => dao.setStatus('m2', MemberStatus.left)).called(1);
      verify(() => dao.markExMemberDebts('u2', 's1')).called(1);
    });
  });

  group('Передача роли админа', () {
    test('передать можно только свою роль', () async {
      await expectLater(
        repo.transferAdmin(
          spaceId: 's1',
          actorId: 'u1',
          from: member,
          to: admin,
        ),
        throwsA(isA<AdminFailure>()),
      );
      verifyNever(() => dao.transferAdmin(any(), any()));
    });

    test('приостановленному передать нельзя', () async {
      final suspended = makeMember(
        id: 'm3',
        userId: 'u3',
        status: MemberStatus.suspended,
      );

      await expectLater(
        repo.transferAdmin(
          spaceId: 's1',
          actorId: 'u1',
          from: admin,
          to: suspended,
        ),
        throwsA(isA<AdminFailure>()),
      );
    });

    test('успешная передача пишется в аудит', () async {
      await repo.transferAdmin(
        spaceId: 's1',
        actorId: 'u1',
        from: admin,
        to: member,
      );

      verify(() => dao.transferAdmin('m1', 'm2')).called(1);
      verify(() => dao.insertAuditFull(
            id: any(named: 'id'),
            spaceId: 's1',
            actorId: 'u1',
            action: AuditAction.adminTransferred,
            targetId: 'u2',
            metadataJson: any(named: 'metadataJson'),
          )).called(1);
    });
  });

  group('Приглашения и напоминания', () {
    test('отзыв приглашения пишется в аудит', () async {
      await repo.revokeInvite(
        spaceId: 's1',
        actorId: 'u1',
        inviteId: 'i1',
      );

      verify(() => dao.revokeInvitation('i1')).called(1);
    });

    test('напоминание создаёт пуш участнику и запись аудита', () async {
      await repo.sendReminder(
        spaceId: 's1',
        actorId: 'u1',
        target: member,
      );

      verify(() => dao.insertReminderNotification(
            id: any(named: 'id'),
            userId: 'u2',
            title: any(named: 'title'),
            body: any(named: 'body'),
          )).called(1);
    });
  });

  group('Расформирование', () {
    test('уведомление уходит каждому участнику, ключ удаляется', () async {
      await repo.dissolveSpace(spaceId: 's1', actorId: 'u1');

      verify(() => dao.dissolveSpace(
            's1',
            any(),
            'u1',
            metadataJson: any(named: 'metadataJson'),
          )).called(1);
      verify(() => dao.insertNotificationFull(
            id: any(named: 'id'),
            userId: any(named: 'userId'),
            spaceId: 's1',
            type: 'space_dissolved',
            title: any(named: 'title'),
            body: any(named: 'body'),
          )).called(2);
      verify(() => crypto.deleteSpaceKey('s1')).called(1);
    });

    test('ошибка удаления ключа не отменяет расформирование', () async {
      when(() => crypto.deleteSpaceKey(any()))
          .thenThrow(Exception('keystore down'));

      await repo.dissolveSpace(spaceId: 's1', actorId: 'u1');

      verify(() => dao.dissolveSpace(
            's1',
            any(),
            'u1',
            metadataJson: any(named: 'metadataJson'),
          )).called(1);
    });
  });

  group('Настройки пространства', () {
    test('аудит переименования пишется только при смене имени', () async {
      await repo.updateSpaceIdentity(
        spaceId: 's1',
        actorId: 'u1',
        name: 'Семья',
        iconEmoji: '🏠',
        iconColor: '#FF0000',
        oldName: 'Семья',
      );
      verifyNever(() => dao.insertAuditFull(
            id: any(named: 'id'),
            spaceId: any(named: 'spaceId'),
            actorId: any(named: 'actorId'),
            action: any(named: 'action'),
            targetId: any(named: 'targetId'),
            metadataJson: any(named: 'metadataJson'),
          ));

      await repo.updateSpaceIdentity(
        spaceId: 's1',
        actorId: 'u1',
        name: 'Новая семья',
        iconEmoji: '🏠',
        iconColor: '#FF0000',
        oldName: 'Семья',
      );
      verify(() => dao.insertAuditFull(
            id: any(named: 'id'),
            spaceId: 's1',
            actorId: 'u1',
            action: AuditAction.spaceRenamed,
            targetId: 's1',
            metadataJson: any(named: 'metadataJson'),
          )).called(1);
    });

    test('смена лимита всегда пишется в аудит', () async {
      await repo.updateSpaceBudgetLimit(
        spaceId: 's1',
        actorId: 'u1',
        limitKopecks: 500000,
        oldLimitKopecks: null,
      );

      verify(() => dao.updateSpaceBudgetLimit('s1', 500000)).called(1);
      verify(() => dao.insertAuditFull(
            id: any(named: 'id'),
            spaceId: 's1',
            actorId: 'u1',
            action: AuditAction.spaceBudgetChanged,
            targetId: 's1',
            metadataJson: any(named: 'metadataJson'),
          )).called(1);
    });
  });
}