import 'package:budget_assistant/features/admin/domain/entities/admin_entities.dart';
import 'package:budget_assistant/features/admin/domain/repositories/admin_repository.dart';
import 'package:budget_assistant/features/admin/domain/usecases/space_settings_usecases.dart';

/// Этап 24: заглушка репозитория админки для доменных тестов.
/// SQL-агрегация живёт в AdminDao — здесь только делегирование и запись вызовов.
class FakeAdminRepository implements AdminRepository {
  List<MemberInfo> members = <MemberInfo>[];
  SpaceInfo? spaceInfo;
  ActivityStats activity = const ActivityStats(
    tx7d: 0,
    tx30d: 0,
    monthExpenseKopecks: 0,
    monthIncomeKopecks: 0,
  );
  List<InvitationInfo> invitations = <InvitationInfo>[];
  List<AuditEntry> audit = <AuditEntry>[];
  int exMemberDebtCount = 0;
  bool adminFlag = true;
  SpaceSettingsRow? spaceSettings;
  SpaceStatsRow spaceStats = const SpaceStatsRow(
    accountsCount: 0,
    transactionsCount: 0,
    familyBalanceKopecks: 0,
  );
  SpaceExportBundle exportBundle = const SpaceExportBundle(
    members: [],
    accounts: [],
    transactions: [],
    goals: [],
    debts: [],
  );
  InvitationInfo generatedInvite = makeInvitation();
  String acceptedSpaceId = 's1';

  Object? error;
  final List<String> calls = <String>[];
  final List<({String memberId, MemberRole role})> roleChanges =
      <({String memberId, MemberRole role})>[];
  final List<String> suspended = <String>[];
  final List<String> resumed = <String>[];
  final List<String> removed = <String>[];
  final List<({String from, String to})> transfers =
      <({String from, String to})>[];
  final List<String> reminded = <String>[];
  final List<String> dissolved = <String>[];
  final List<MemberRole> inviteRoles = <MemberRole>[];
  final List<String> revokedInvites = <String>[];
  final List<({String userId, String spaceId})> heartbeats =
      <({String userId, String spaceId})>[];
  final List<({String name, String emoji, String color})> identityUpdates =
      <({String name, String emoji, String color})>[];
  final List<int?> budgetUpdates = <int?>[];
  final List<InviteBundle> acceptedBundles = <InviteBundle>[];
  final List<({AuditAction action, String? targetId})> auditLogs =
      <({AuditAction action, String? targetId})>[];

  void _enter(String name) {
    calls.add(name);
    final e = error;
    if (e != null) throw e;
  }

  @override
  Stream<List<MemberInfo>> watchMembers(String spaceId) {
    _enter('watchMembers');
    return Stream.value(members);
  }

  @override
  Stream<SpaceInfo?> watchSpaceInfo(String spaceId) {
    _enter('watchSpaceInfo');
    return Stream.value(spaceInfo);
  }

  @override
  Stream<ActivityStats> watchActivity(String spaceId) {
    _enter('watchActivity');
    return Stream.value(activity);
  }

  @override
  Stream<List<InvitationInfo>> watchInvitations(String spaceId) {
    _enter('watchInvitations');
    return Stream.value(invitations);
  }

  @override
  Stream<List<AuditEntry>> watchAudit(String spaceId) {
    _enter('watchAudit');
    return Stream.value(audit);
  }

  @override
  Stream<List<AuditEntry>> watchAuditFiltered(
    String spaceId, {
    DateTime? since,
    List<String>? actionTypes,
  }) {
    _enter('watchAuditFiltered');
    return Stream.value(audit);
  }

  @override
  Future<void> logAudit({
    required String spaceId,
    required String actorId,
    required AuditAction action,
    String? targetId,
    Map<String, dynamic>? metadata,
  }) async {
    _enter('logAudit');
    auditLogs.add((action: action, targetId: targetId));
  }

  @override
  Stream<int> watchExMemberDebtCount(String spaceId) {
    _enter('watchExMemberDebtCount');
    return Stream.value(exMemberDebtCount);
  }

  @override
  Future<bool> isAdmin(String userId, String spaceId) async {
    _enter('isAdmin');
    return adminFlag;
  }

  @override
  Future<void> updateLastActive(String userId, String spaceId) async {
    _enter('updateLastActive');
    heartbeats.add((userId: userId, spaceId: spaceId));
  }

  @override
  Future<void> changeRole({
    required String spaceId,
    required String actorId,
    required MemberInfo target,
    required MemberRole newRole,
  }) async {
    _enter('changeRole');
    roleChanges.add((memberId: target.id, role: newRole));
  }

  @override
  Future<void> suspend({
    required String spaceId,
    required String actorId,
    required MemberInfo target,
  }) async {
    _enter('suspend');
    suspended.add(target.id);
  }

  @override
  Future<void> resume({
    required String spaceId,
    required String actorId,
    required MemberInfo target,
  }) async {
    _enter('resume');
    resumed.add(target.id);
  }

  @override
  Future<void> remove({
    required String spaceId,
    required String actorId,
    required MemberInfo target,
  }) async {
    _enter('remove');
    removed.add(target.id);
  }

  @override
  Future<void> transferAdmin({
    required String spaceId,
    required String actorId,
    required MemberInfo from,
    required MemberInfo to,
  }) async {
    _enter('transferAdmin');
    transfers.add((from: from.id, to: to.id));
  }

  @override
  Future<InvitationInfo> generateInvite({
    required String spaceId,
    required String actorId,
    required MemberRole role,
  }) async {
    _enter('generateInvite');
    inviteRoles.add(role);
    return generatedInvite;
  }

  @override
  Future<void> revokeInvite({
    required String spaceId,
    required String actorId,
    required String inviteId,
  }) async {
    _enter('revokeInvite');
    revokedInvites.add(inviteId);
  }

  @override
  Future<void> sendReminder({
    required String spaceId,
    required String actorId,
    required MemberInfo target,
  }) async {
    _enter('sendReminder');
    reminded.add(target.id);
  }

  @override
  Future<void> dissolveSpace({
    required String spaceId,
    required String actorId,
  }) async {
    _enter('dissolveSpace');
    dissolved.add(spaceId);
  }

  @override
  Stream<SpaceSettingsRow?> watchSpaceSettings(String spaceId) {
    _enter('watchSpaceSettings');
    return Stream.value(spaceSettings);
  }

  @override
  Stream<SpaceStatsRow> watchSpaceStats(String spaceId) {
    _enter('watchSpaceStats');
    return Stream.value(spaceStats);
  }

  @override
  Future<SpaceExportBundle> fetchSpaceExportBundle(String spaceId) async {
    _enter('fetchSpaceExportBundle');
    return exportBundle;
  }

  @override
  Future<void> updateSpaceIdentity({
    required String spaceId,
    required String actorId,
    required String name,
    required String iconEmoji,
    required String iconColor,
    required String oldName,
  }) async {
    _enter('updateSpaceIdentity');
    identityUpdates.add((name: name, emoji: iconEmoji, color: iconColor));
  }

  @override
  Future<void> updateSpaceBudgetLimit({
    required String spaceId,
    required String actorId,
    required int? limitKopecks,
    required int? oldLimitKopecks,
  }) async {
    _enter('updateSpaceBudgetLimit');
    budgetUpdates.add(limitKopecks);
  }

  @override
  Future<String> acceptInvitation({
    required InviteBundle bundle,
    required String userId,
  }) async {
    _enter('acceptInvitation');
    acceptedBundles.add(bundle);
    return acceptedSpaceId;
  }
}

/// Фабрика участника для тестов.
MemberInfo makeMember({
  String id = 'm1',
  String userId = 'u1',
  String spaceId = 's1',
  MemberRole role = MemberRole.member,
  MemberStatus status = MemberStatus.active,
  DateTime? lastActiveAt,
}) =>
    MemberInfo(
      id: id,
      spaceId: spaceId,
      userId: userId,
      displayName: 'Пользователь $userId',
      role: role,
      status: status,
      joinedAt: DateTime.utc(2026),
      lastActiveAt: lastActiveAt,
      openDebtsCount: 0,
      openDebtsAmountKopecks: 0,
      tx30d: 0,
      txBeforeLeft: 0,
    );

/// Фабрика приглашения для тестов.
InvitationInfo makeInvitation({
  String id = 'i1',
  String spaceId = 's1',
  MemberRole role = MemberRole.member,
  String status = 'active',
  DateTime? expiresAt,
}) =>
    InvitationInfo(
      id: id,
      spaceId: spaceId,
      role: role,
      status: status,
      expiresAt:
          expiresAt ?? DateTime.now().toUtc().add(const Duration(hours: 24)),
      createdAt: DateTime.utc(2026),
      deepLink: 'budgetassistant://join?token=x',
    );