import 'package:flutter/material.dart' show Color, IconData;
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:budget_assistant/core/theme/app_colors.dart';
import 'package:budget_assistant/features/admin/data/daos/admin_dao.dart';
import 'package:budget_assistant/features/admin/domain/entities/admin_entities.dart';
import 'package:budget_assistant/features/admin/domain/usecases/audit_log_usecases.dart';
import 'package:budget_assistant/features/privacy/domain/models/balance_visibility_mode.dart';
import 'package:budget_assistant/features/privacy/presentation/privacy_formatter.dart';

class _MockAdminDao extends Mock implements AdminDao {}

class _MockPrivacyFormatter extends Mock implements PrivacyFormatter {}

/// Этап 24: форматирование ВСЕХ 18 действий журнала (ТЗ 6.3.35).
/// Каждое действие обязано дать описание, иконку, цвет и заголовок.
AuditEntry _entry(AuditAction a, {String? targetId = 'u2', String json = '{}'}) =>
    AuditEntry(
      id: 'a1',
      action: a,
      actorUserId: 'u1',
      targetId: targetId,
      metadataJson: json,
      createdAt: DateTime.utc(2026, 7, 15, 14, 30),
      syncStatus: 'pending',
    );

void main() {
  setUpAll(() => registerFallbackValue(BalanceVisibilityMode.visible));

  late _MockAdminDao dao;
  late _MockPrivacyFormatter pf;
  late FormatAuditEntryUseCase useCase;

  setUp(() {
    dao = _MockAdminDao();
    pf = _MockPrivacyFormatter();
    when(() => dao.userNameById('u1')).thenAnswer((_) async => 'Иван');
    when(() => dao.userNameById('u2')).thenAnswer((_) async => 'Пётр');
    when(() => pf.formatName(any(), any()))
        .thenAnswer((inv) => inv.positionalArguments[0] as String);
    useCase = FormatAuditEntryUseCase(GetUserNameUseCase(dao));
  });

  Future<FormattedAuditEntry> format(AuditEntry e) =>
      useCase(e, pf, BalanceVisibilityMode.visible);

  test('все 18 действий дают полное описание без null', () async {
    for (final a in AuditAction.values) {
      final r = await format(_entry(a));

      expect(r.description, isNotEmpty, reason: a.name);
      expect(r.description, isNot(contains('null')), reason: a.name);
      expect(r.title, a.label);
      expect(r.icon, isA<IconData>());
      expect(r.iconColor, isA<Color>());
      expect(r.time, matches(RegExp(r'^\d{2}:\d{2}$')));
    }
  });

  test('без цели описание использует заглушку участника', () async {
    for (final a in AuditAction.values) {
      final r = await format(_entry(a, targetId: null));

      expect(r.description, isNotEmpty, reason: a.name);
      expect(r.description, isNot(contains('null')), reason: a.name);
    }
  });

  test('действия различаются иконками', () async {
    final icons = <IconData>{};
    for (final a in AuditAction.values) {
      icons.add((await format(_entry(a))).icon);
    }

    expect(icons.length, greaterThan(10));
  });

  test('цветовые группы соответствуют смыслу действия', () async {
    expect((await format(_entry(AuditAction.memberInvited))).iconColor,
        AppColors.colorIncome);
    expect((await format(_entry(AuditAction.memberRemoved))).iconColor,
        AppColors.colorExpense);
    expect((await format(_entry(AuditAction.roleChanged))).iconColor,
        AppColors.colorTransfer);
    expect((await format(_entry(AuditAction.adminTransferred))).iconColor,
        AppColors.colorWarning);
    expect((await format(_entry(AuditAction.memberSuspended))).iconColor,
        AppColors.textSecondary);
  });

  test('additionalInfo: причина важнее пары ролей и числа участников',
      () async {
    final reason = await format(_entry(
      AuditAction.memberRemoved,
      json: '{"reason":"спам","from":"member","to":"admin","members_count":3}',
    ));
    final roles = await format(_entry(
      AuditAction.roleChanged,
      json: '{"from":"member","to":"admin","members_count":3}',
    ));
    final count = await format(_entry(
      AuditAction.spaceDissolved,
      json: '{"members_count":3}',
    ));

    expect(reason.additionalInfo, 'Причина: спам');
    expect(roles.additionalInfo, 'member → admin');
    expect(count.additionalInfo, 'Участников: 3');
  });
}