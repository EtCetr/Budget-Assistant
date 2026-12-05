import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:budget_assistant/features/admin/data/daos/admin_dao.dart';
import 'package:budget_assistant/features/admin/domain/entities/admin_entities.dart';
import 'package:budget_assistant/features/admin/domain/usecases/audit_log_usecases.dart';
import '../../../helpers/fake_path_provider.dart';

class _MockAdminDao extends Mock implements AdminDao {}

/// Этап 24: CSV-экспорт журнала аудита (ТЗ 6.3.35.7).
/// UTF-8 с BOM, имена открытые (осознанное действие админа),
/// сохранение через свой MediaStore-канал.
AuditEntry _entry({
  AuditAction action = AuditAction.roleChanged,
  String? targetId = 'u2',
  String metadataJson = '{"from":"member","to":"admin"}',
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
  late _MockAdminDao dao;
  late Directory dir;
  late ExportAuditLogUseCase useCase;

  setUp(() {
    dir = installFakePaths();
    dao = _MockAdminDao();
    when(() => dao.watchAuditFiltered(
          any(),
          since: any(named: 'since'),
          actionTypes: any(named: 'actionTypes'),
        )).thenAnswer((_) => Stream.value([_entry()]));
    when(() => dao.userNameById('u1')).thenAnswer((_) async => 'Иван');
    when(() => dao.userNameById('u2')).thenAnswer((_) async => 'Пётр');
    useCase = ExportAuditLogUseCase(
      dao: dao,
      names: GetUserNameUseCase(dao),
    );
  });

  tearDown(() {
    removeSaveToDownloads();
    removeFakePaths(dir);
  });

  test('CSV начинается с BOM и содержит заголовок', () async {
    final path = await useCase(spaceId: 's1');

    final bytes = File(path).readAsBytesSync();
    expect(bytes.sublist(0, 3), [0xEF, 0xBB, 0xBF]);
    final text = String.fromCharCodes(bytes.sublist(3));
    expect(text, contains('Timestamp,Action,Actor,Target,Details'));
  });

  test('строка содержит dbValue действия и имена из users', () async {
    final path = await useCase(spaceId: 's1');

    final text = File(path).readAsStringSync();

    expect(text, contains('roleChanged'));
    expect(text, contains('Иван'));
    expect(text, contains('Пётр'));
    expect(text, contains('from: member'));
  });

  test('кавычки в имени удваиваются по правилам CSV', () async {
    when(() => dao.userNameById('u1'))
        .thenAnswer((_) async => 'Иван "Босс"');

    final path = await useCase(spaceId: 's1');

    expect(File(path).readAsStringSync(), contains('""Босс""'));
  });

  test('битый metadata_json даёт пустой Details без падения', () async {
    when(() => dao.watchAuditFiltered(
          any(),
          since: any(named: 'since'),
          actionTypes: any(named: 'actionTypes'),
        )).thenAnswer(
      (_) => Stream.value([_entry(metadataJson: '{не json')]),
    );

    final path = await useCase(spaceId: 's1');

    expect(File(path).existsSync(), isTrue);
    expect(File(path).readAsStringSync(), contains('roleChanged'));
  });

  test('период пробрасывается в DAO', () async {
    final since = DateTime.utc(2026, 7, 1);

    await useCase(spaceId: 's1', since: since);

    verify(() => dao.watchAuditFiltered('s1', since: since)).called(1);
  });

  test('saveToDownloads возвращает uri нативного слоя', () async {
    mockSaveToDownloads(result: 'content://downloads/42');
    final path = await useCase(spaceId: 's1');

    expect(await useCase.saveToDownloads(path), 'content://downloads/42');
  });

  test('null-ответ нативного слоя даёт понятный фолбэк', () async {
    mockSaveToDownloads(result: null);
    final path = await useCase(spaceId: 's1');

    final saved = await useCase.saveToDownloads(path);

    expect(saved, startsWith('Downloads/BudgetAssistant/'));
    expect(saved, endsWith('.csv'));
  });
}