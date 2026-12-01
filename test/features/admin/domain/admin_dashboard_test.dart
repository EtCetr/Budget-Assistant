import 'package:flutter_test/flutter_test.dart';
import 'package:budget_assistant/features/admin/domain/entities/admin_entities.dart';
import 'package:budget_assistant/features/admin/domain/usecases/dashboard_usecases.dart';
import '../../../helpers/fake_admin_repository.dart';

/// Этап 24: дашборд админки (ТЗ 6.3.32, D17-15).
/// soloAdmin только при активных > 1; неактивность 30+ дней; долги вышедших.
void main() {
  late FakeAdminRepository repo;
  late GetCriticalAlertsUseCase alerts;
  late GetMemberStatsUseCase stats;

  final now = DateTime.now().toUtc();
  final longAgo = DateTime.now().toUtc().subtract(const Duration(days: 40));

  setUp(() {
    repo = FakeAdminRepository();
    alerts = GetCriticalAlertsUseCase(repo);
    stats = GetMemberStatsUseCase(repo);
  });

  group('Watch-делегирование', () {
    test('информация о пространстве приходит из репозитория', () async {
      repo.spaceInfo = SpaceInfo(
        id: 's1',
        name: 'Семья',
        createdAt: DateTime.utc(2026),
        membersCount: 3,
      );

      final info = await WatchSpaceInfoUseCase(repo)('s1').first;

      expect(info!.membersCount, 3);
      expect(repo.calls, ['watchSpaceInfo']);
    });

    test('статистика активности делегируется', () async {
      repo.activity = const ActivityStats(
        tx7d: 5,
        tx30d: 20,
        monthExpenseKopecks: 100000,
        monthIncomeKopecks: 200000,
      );

      final a = await WatchActivityStatsUseCase(repo)('s1').first;

      expect(a.tx30d, 20);
      expect(a.monthIncomeKopecks, 200000);
    });

    test('список участников делегируется', () async {
      repo.members = [makeMember()];

      expect(await WatchMembersUseCase(repo)('s1').first, hasLength(1));
    });

    test('приглашения делегируются', () async {
      repo.invitations = [makeInvitation()];

      expect(await WatchInvitationsUseCase(repo)('s1').first, hasLength(1));
    });

    test('журнал аудита делегируется', () async {
      repo.audit = [
        AuditEntry(
          id: 'a1',
          action: AuditAction.roleChanged,
          actorUserId: 'u1',
          metadataJson: '{}',
          createdAt: DateTime.utc(2026),
          syncStatus: 'pending',
        ),
      ];

      expect(await WatchAuditLogUseCase(repo)('s1').first, hasLength(1));
    });
  });

  group('Критические алерты', () {
    Future<List<CriticalAlert>> run() => alerts('s1').first;

    test('один админ при двух активных — нужен резерв', () async {
      repo.members = [
        makeMember(id: 'm1', userId: 'u1', role: MemberRole.admin,
            lastActiveAt: now),
        makeMember(id: 'm2', userId: 'u2', lastActiveAt: now),
      ];

      final list = await run();

      expect(
        list.map((a) => a.type),
        contains(CriticalAlertType.soloAdmin),
      );
    });

    test('соло-группа из одного участника — алерта нет (D17-15)', () async {
      repo.members = [
        makeMember(role: MemberRole.admin, lastActiveAt: now),
      ];

      expect(
        (await run()).map((a) => a.type),
        isNot(contains(CriticalAlertType.soloAdmin)),
      );
    });

    test('два админа — алерта нет', () async {
      repo.members = [
        makeMember(id: 'm1', userId: 'u1', role: MemberRole.admin,
            lastActiveAt: now),
        makeMember(id: 'm2', userId: 'u2', role: MemberRole.admin,
            lastActiveAt: now),
      ];

      expect(
        (await run()).map((a) => a.type),
        isNot(contains(CriticalAlertType.soloAdmin)),
      );
    });

    test('неактивные 30+ дней считаются, включая без синхронизаций',
        () async {
      repo.members = [
        makeMember(id: 'm1', userId: 'u1', role: MemberRole.admin,
            lastActiveAt: now),
        makeMember(id: 'm2', userId: 'u2', lastActiveAt: longAgo),
        makeMember(id: 'm3', userId: 'u3'),
      ];

      final hit = (await run())
          .firstWhere((a) => a.type == CriticalAlertType.inactiveMembers);

      expect(hit.affectedCount, 2);
    });

    test('открытые долги вышедших участников дают алерт', () async {
      repo.members = [
        makeMember(role: MemberRole.admin, lastActiveAt: now),
      ];
      repo.exMemberDebtCount = 3;

      final hit = (await run())
          .firstWhere((a) => a.type == CriticalAlertType.exMemberDebt);

      expect(hit.affectedCount, 3);
    });

    test('всё в порядке — алертов нет', () async {
      repo.members = [
        makeMember(id: 'm1', userId: 'u1', role: MemberRole.admin,
            lastActiveAt: now),
        makeMember(id: 'm2', userId: 'u2', role: MemberRole.admin,
            lastActiveAt: now),
      ];

      expect(await run(), isEmpty);
    });
  });

  group('Статистика участников', () {
    Future<MemberStats> run() => stats('s1').first;

    test('вышедшие не входят в общее число, suspended считается отдельно',
        () async {
      repo.members = [
        makeMember(id: 'm1', userId: 'u1', role: MemberRole.admin,
            lastActiveAt: now),
        makeMember(id: 'm2', userId: 'u2', status: MemberStatus.suspended),
        makeMember(id: 'm3', userId: 'u3', status: MemberStatus.left),
      ];

      final s = await run();

      expect(s.total, 2);
      expect(s.suspended, 1);
      expect(s.admins, 1);
    });

    test('приостановленный админ не считается активным админом', () async {
      repo.members = [
        makeMember(role: MemberRole.admin, status: MemberStatus.suspended),
      ];

      expect((await run()).admins, 0);
    });

    test('неактивные 30+ дней попадают в счётчик', () async {
      repo.members = [
        makeMember(id: 'm1', userId: 'u1', lastActiveAt: longAgo),
        makeMember(id: 'm2', userId: 'u2'),
        makeMember(id: 'm3', userId: 'u3', lastActiveAt: now),
      ];

      expect((await run()).inactive30d, 2);
    });

    test('в ожидании только активные и неистёкшие приглашения', () async {
      repo.invitations = [
        makeInvitation(id: 'i1'),
        makeInvitation(
          id: 'i2',
          expiresAt: now.subtract(const Duration(hours: 1)),
        ),
        makeInvitation(id: 'i3', status: 'revoked'),
      ];

      expect((await run()).pendingInvites, 1);
    });
  });
}