import 'package:flutter/material.dart' show Color, IconData;
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:budget_assistant/features/admin/data/daos/admin_dao.dart';
import 'package:budget_assistant/features/admin/domain/entities/admin_entities.dart';
import 'package:budget_assistant/features/admin/domain/repositories/admin_repository.dart';
import 'package:budget_assistant/features/admin/domain/usecases/audit_log_usecases.dart';
import 'package:budget_assistant/features/privacy/domain/models/balance_visibility_mode.dart';
import 'package:budget_assistant/features/privacy/presentation/privacy_formatter.dart';

class _MockAdminDao extends Mock implements AdminDao {}

class _MockAdminRepository extends Mock implements AdminRepository {}

class _MockPrivacyFormatter extends Mock implements PrivacyFormatter {}

/// Этап 24: журнал аудита (ТЗ 6.3.35).
/// Имена берутся из users, а НЕ из metadata_json; приватность — через
/// PrivacyFormatter (хардкод маски запрещён).
///
/// LogAuditActionUseCase.call — стрелочная функция без async: мок бросает
/// СИНХРОННО, поэтому проверка отказа обязана быть в замыкании () => ...,
/// иначе исключение вылетает до expectLater.
AuditEntry _entry({
  AuditAction action = AuditAction.roleChanged,
  String? targetId = 'u2',
  String metadataJson = '{}',
}) =>
    AuditEntry(
      id: 'a1',
      action: action,
      actorUserId: 'u1',
      targetId: targetId,
      metadataJson: metadataJson,
      createdAt: DateTime.utc(2026, 7, 15, 14, 30),
      syncStatus: 'pending',
    );

void main() {
  setUpAll(() {
    registerFallbackValue(BalanceVisibilityMode.visible);
    registerFallbackValue(AuditAction.roleChanged);
    registerFallbackValue(<String, dynamic>{});
  });

  group('CalculateAuditStatsUseCase', () {
    const useCase = CalculateAuditStatsUseCase();

    test('пустой журнал — все счётчики нулевые', () {
      final s = useCase(const []);

      expect(s.invitations, 0);
      expect(s.removals, 0);
      expect(s.roleChanges, 0);
      expect(s.adminTransfers, 0);
      expect(s.emergencyPromotions, 0);
    });

    test('приглашения складываются из трёх действий', () {
      final s = useCase([
        _entry(action: AuditAction.memberInvited),
        _entry(action: AuditAction.memberJoined),
        _entry(action: AuditAction.inviteGenerated),
        _entry(action: AuditAction.inviteRevoked),
      ]);

      expect(s.invitations, 3);
    });

    test('удаления складываются из удаления и выхода', () {
      final s = useCase([
        _entry(action: AuditAction.memberRemoved),
        _entry(action: AuditAction.memberLeft),
      ]);

      expect(s.removals, 2);
    });

    test('повышения: аварийное и авто считаются вместе', () {
      final s = useCase([
        _entry(action: AuditAction.roleChanged),
        _entry(action: AuditAction.adminTransferred),
        _entry(action: AuditAction.emergencyPromotion),
        _entry(action: AuditAction.autoPromotion),
      ]);

      expect(s.roleChanges, 1);
      expect(s.adminTransfers, 1);
      expect(s.emergencyPromotions, 2);
    });
  });

  group('GetUserNameUseCase', () {
    late _MockAdminDao dao;
    late GetUserNameUseCase useCase;

    setUp(() {
      dao = _MockAdminDao();
      useCase = GetUserNameUseCase(dao);
      when(() => dao.userNameById('u1')).thenAnswer((_) async => 'Иван');
    });

    test('имя приходит из DAO', () async {
      expect(await useCase('u1'), 'Иван');
    });

    test('повторный вызов берётся из кэша, DAO не дёргается', () async {
      await useCase('u1');
      await useCase('u1');

      verify(() => dao.userNameById('u1')).called(1);
    });

    test('пустое имя, null и ошибка DAO дают заглушку', () async {
      when(() => dao.userNameById('empty')).thenAnswer((_) async => '');
      when(() => dao.userNameById('none')).thenAnswer((_) async => null);
      when(() => dao.userNameById('bad')).thenThrow(Exception('db down'));

      expect(await useCase('empty'), 'Неизвестный пользователь');
      expect(await useCase('none'), 'Неизвестный пользователь');
      expect(await useCase('bad'), 'Неизвестный пользователь');
    });
  });

  group('FormatAuditEntryUseCase', () {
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

    Future<FormattedAuditEntry> format(
      AuditEntry e, {
      BalanceVisibilityMode mode = BalanceVisibilityMode.visible,
    }) =>
        useCase(e, pf, mode);

    test('повышение до админа описывается как «повысил»', () async {
      final r = await format(
        _entry(metadataJson: '{"from":"member","to":"admin"}'),
      );

      expect(r.description, contains('Иван повысил Пётр до админа'));
      expect(r.title, AuditAction.roleChanged.label);
      expect(r.additionalInfo, 'member → admin');
      expect(r.icon, isA<IconData>());
      expect(r.iconColor, isA<Color>());
      expect(r.time, matches(RegExp(r'^\d{2}:\d{2}$')));
    });

    test('понижение описывается как «понизил»', () async {
      final r = await format(
        _entry(metadataJson: '{"from":"admin","to":"member"}'),
      );

      expect(r.description, contains('понизил'));
      expect(r.description, contains('до участника'));
    });

    test('приглашение и расформирование получают свои описания', () async {
      final invited = await format(
        _entry(action: AuditAction.memberInvited),
      );
      final dissolved = await format(
        _entry(action: AuditAction.spaceDissolved, targetId: null),
      );

      expect(invited.description, 'Иван пригласил Пётр');
      expect(dissolved.description, contains('расформировал пространство'));
    });

    test('additionalInfo: причина и число участников', () async {
      final reason = await format(
        _entry(
          action: AuditAction.memberRemoved,
          metadataJson: '{"reason":"спам"}',
        ),
      );
      final count = await format(
        _entry(
          action: AuditAction.spaceDissolved,
          metadataJson: '{"members_count":3}',
        ),
      );

      expect(reason.additionalInfo, 'Причина: спам');
      expect(count.additionalInfo, 'Участников: 3');
    });

    test('битый metadata_json не роняет форматирование', () async {
      final r = await format(_entry(metadataJson: '{не json'));

      expect(r.description, isNotEmpty);
      expect(r.additionalInfo, isNull);
    });

    test('скрытый режим маскирует имена через форматтер', () async {
      when(() => pf.formatName(any(), BalanceVisibilityMode.hidden))
          .thenReturn('***');

      final r = await format(
        _entry(action: AuditAction.memberInvited),
        mode: BalanceVisibilityMode.hidden,
      );

      expect(r.description, '*** пригласил ***');
      expect(r.description, isNot(contains('Иван')));
    });
  });

  group('LogAuditActionUseCase', () {
    late _MockAdminRepository repo;
    late LogAuditActionUseCase useCase;

    setUp(() {
      repo = _MockAdminRepository();
      useCase = LogAuditActionUseCase(repo);
      when(() => repo.logAudit(
            spaceId: any(named: 'spaceId'),
            actorId: any(named: 'actorId'),
            action: any(named: 'action'),
            targetId: any(named: 'targetId'),
            metadata: any(named: 'metadata'),
          )).thenAnswer((_) async {});
    });

    test('все параметры уходят в репозиторий', () async {
      await useCase(
        spaceId: 's1',
        actorId: 'u1',
        action: AuditAction.spaceDataExported,
        targetId: 's1',
        metadata: {'export_type': 'year_in_review'},
      );

      verify(() => repo.logAudit(
            spaceId: 's1',
            actorId: 'u1',
            action: AuditAction.spaceDataExported,
            targetId: 's1',
            metadata: {'export_type': 'year_in_review'},
          )).called(1);
    });

    test('ошибка репозитория пробрасывается', () async {
      when(() => repo.logAudit(
            spaceId: any(named: 'spaceId'),
            actorId: any(named: 'actorId'),
            action: any(named: 'action'),
            targetId: any(named: 'targetId'),
            metadata: any(named: 'metadata'),
          )).thenThrow(Exception('db down'));

      await expectLater(
        () => useCase(
          spaceId: 's1',
          actorId: 'u1',
          action: AuditAction.roleChanged,
        ),
        throwsA(isA<Exception>()),
      );
    });
  });
}