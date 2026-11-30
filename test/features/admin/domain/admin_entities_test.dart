import 'package:flutter_test/flutter_test.dart';
import 'package:budget_assistant/features/admin/domain/entities/admin_entities.dart';

/// Этап 24: сущности админки (ТЗ 6.3.32–6.3.36).
/// AuditAction хранится в БД как camelCase (D18-8), но fromDb понимает
/// и легаси snake_case воркера Этапа 17.
void main() {
  group('MemberRole', () {
    test('две роли, dbValue совпадает с именем', () {
      expect(MemberRole.values.length, 2);
      for (final r in MemberRole.values) {
        expect(r.dbValue, r.name);
        expect(r.label, isNotEmpty);
      }
      expect(MemberRole.admin.label, 'Админ');
      expect(MemberRole.member.label, 'Участник');
    });

    test('fromDb: неизвестное и null откатываются в member', () {
      expect(MemberRole.fromDb('admin'), MemberRole.admin);
      expect(MemberRole.fromDb('member'), MemberRole.member);
      expect(MemberRole.fromDb(null), MemberRole.member);
      expect(MemberRole.fromDb('owner'), MemberRole.member);
    });
  });

  group('MemberStatus', () {
    test('три статуса с подписями', () {
      expect(MemberStatus.values.length, 3);
      expect(MemberStatus.active.label, 'Активен');
      expect(MemberStatus.suspended.label, 'Приостановлен');
      expect(MemberStatus.left.label, 'Вышел');
      for (final s in MemberStatus.values) {
        expect(s.dbValue, s.name);
      }
    });

    test('fromDb: неизвестное и null откатываются в active', () {
      expect(MemberStatus.fromDb('left'), MemberStatus.left);
      expect(MemberStatus.fromDb(null), MemberStatus.active);
      expect(MemberStatus.fromDb('banned'), MemberStatus.active);
    });
  });

  group('AuditAction', () {
    test('18 действий, dbValue совпадает с именем', () {
      expect(AuditAction.values.length, 18);
      for (final a in AuditAction.values) {
        expect(a.dbValue, a.name);
      }
    });

    test('подписи заполнены и уникальны', () {
      final labels = <String>{};
      for (final a in AuditAction.values) {
        expect(a.label, isNotEmpty, reason: 'нет label у ${a.name}');
        labels.add(a.label);
      }
      expect(labels.length, AuditAction.values.length);
    });

    test('fromDb понимает легаси snake_case (D18-8)', () {
      const legacy = {
        'emergency_promotion': AuditAction.emergencyPromotion,
        'auto_promotion': AuditAction.autoPromotion,
        'member_invited': AuditAction.memberInvited,
        'member_joined': AuditAction.memberJoined,
        'member_removed': AuditAction.memberRemoved,
        'member_left': AuditAction.memberLeft,
        'role_changed': AuditAction.roleChanged,
        'admin_transfer': AuditAction.adminTransferred,
        'space_dissolved': AuditAction.spaceDissolved,
        'sync_reminder_sent': AuditAction.syncReminderSent,
      };

      legacy.forEach((key, expected) {
        expect(AuditAction.fromDb(key), expected, reason: key);
      });
    });

    test('fromDb понимает camelCase из БД', () {
      for (final a in AuditAction.values) {
        expect(AuditAction.fromDb(a.dbValue), a);
      }
    });

    test('fromDb: null и мусор откатываются в roleChanged', () {
      expect(AuditAction.fromDb(null), AuditAction.roleChanged);
      expect(AuditAction.fromDb('что-то'), AuditAction.roleChanged);
    });
  });

  group('InviteBundle', () {
    test('round-trip ссылки сохраняет все поля', () {
      const bundle = InviteBundle(
        t: 'token-abc',
        s: 's1',
        e: 'encrypted-salt',
        r: 'admin',
        x: 1794942264000,
      );

      final restored = InviteBundle.fromLink(bundle.toLinkToken());

      expect(restored, bundle);
    });

    test('битый токен — AdminFailure', () {
      expect(
        () => InviteBundle.fromLink('не-base64!!!'),
        throwsA(isA<AdminFailure>()),
      );
    });

    test('токен без обязательного поля — AdminFailure', () {
      // base64url от {"t":"x"} — не хватает s/e/r/x.
      const partial = 'eyJ0IjoieCJ9';

      expect(
        () => InviteBundle.fromLink(partial),
        throwsA(isA<AdminFailure>()),
      );
    });
  });

  test('AdminFailure отдаёт сообщение как toString', () {
    const failure = AdminFailure('Недостаточно прав');

    expect(failure, isA<Exception>());
    expect(failure.toString(), 'Недостаточно прав');
    expect(failure.message, 'Недостаточно прав');
  });

  test('три типа критических алертов', () {
    expect(CriticalAlertType.values, [
      CriticalAlertType.soloAdmin,
      CriticalAlertType.inactiveMembers,
      CriticalAlertType.exMemberDebt,
    ]);
  });
}