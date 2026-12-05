import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';
import 'package:mocktail/mocktail.dart';
import 'package:budget_assistant/features/sync/data/crypto/sync_payload_encryptor.dart';
import 'package:budget_assistant/features/sync/data/local/drift_sync_local_source.dart';
import 'package:budget_assistant/features/sync/data/remote/supabase_sync_gateway.dart';
import 'package:budget_assistant/features/sync/data/sync_table_spec.dart';
import 'package:budget_assistant/features/sync/domain/errors/sync_exceptions.dart';
import 'package:budget_assistant/features/sync/domain/models/sync_models.dart';
import 'package:budget_assistant/features/sync/domain/usecases/sync_pending_entities_use_case.dart';

class _MockLocal extends Mock implements DriftSyncLocalSource {}

class _MockRemote extends Mock implements SupabaseSyncGateway {}

class _MockEncryptor extends Mock implements SyncPayloadEncryptor {}

class _MockSpec extends Mock implements SyncTableSpec {}

/// Этап 24: оставшиеся ветки конвейера синка — отказ LWW,
/// конфликт нетранзакционной сущности, сериализация значений конфликта.
void main() {
  setUpAll(() {
    registerFallbackValue(SyncTableSpec.transactions);
    registerFallbackValue(<String, Object?>{});
    registerFallbackValue(<String>[]);
    registerFallbackValue(<Map<String, Object?>>[]);
  });

  late _MockLocal local;
  late _MockRemote remote;
  late _MockEncryptor enc;
  const txSpec = SyncTableSpec.transactions;

  SyncPendingRow row({DateTime? updatedAt, String? spaceId = 's1'}) =>
      SyncPendingRow(
        id: 't1',
        raw: {'id': 't1', 'date': DateTime.utc(2026, 7, 15)},
        updatedAt: updatedAt ?? DateTime.utc(2026, 7, 20),
        spaceId: spaceId,
      );

  setUp(() {
    local = _MockLocal();
    remote = _MockRemote();
    enc = _MockEncryptor();
    when(() => local.fetchPending(any(), limit: any(named: 'limit')))
        .thenAnswer((_) async => const []);
    when(() => remote.fetchRemoteRows(
          table: any(named: 'table'),
          ids: any(named: 'ids'),
        )).thenAnswer((_) async => const []);
    when(() => local.markConflict(any(), any())).thenAnswer((_) async {});
    when(() => local.applyRemoteRow(any(), any())).thenAnswer((_) async {});
    when(() => local.insertConflict(
          entityType: any(named: 'entityType'),
          entityId: any(named: 'entityId'),
          localValue: any(named: 'localValue'),
          remoteValue: any(named: 'remoteValue'),
        )).thenAnswer((_) async {});
    when(() => enc.decryptRow(
          spec: any(named: 'spec'),
          remoteRow: any(named: 'remoteRow'),
          spaceId: any(named: 'spaceId'),
        )).thenAnswer((_) async => {'id': 't1'});
  });

  SyncPendingEntitiesUseCase build(List<SyncTableSpec> specs) =>
      SyncPendingEntitiesUseCase(
        localSource: local,
        remoteGateway: remote,
        encryptor: enc,
        logger: Logger(level: Level.off),
        specs: specs,
      );

  test('отказ расшифровки при LWW — failed, запись не применяется', () async {
    when(() => local.fetchPending(any(), limit: any(named: 'limit')))
        .thenAnswer((_) async => [row()]);
    when(() => remote.fetchRemoteRows(
          table: any(named: 'table'),
          ids: any(named: 'ids'),
        )).thenAnswer((_) async => [
          {'id': 't1', 'updated_at': '2026-07-25T00:00:00Z'},
        ]);
    when(() => enc.decryptRow(
          spec: any(named: 'spec'),
          remoteRow: any(named: 'remoteRow'),
          spaceId: any(named: 'spaceId'),
        )).thenThrow(Exception('key missing'));

    final r = await build([txSpec])();

    expect(r.failed, 1);
    expect(r.resolvedByLww, 0);
    verifyNever(() => local.applyRemoteRow(any(), any()));
  });

  test('нетранзакционная сущность уходит в ручной конфликт', () async {
    final spec = _MockSpec();
    when(() => spec.idColumn).thenReturn('id');
    when(() => spec.updatedAtColumn).thenReturn('updated_at');
    when(() => spec.entityType).thenReturn('accounts');
    when(() => spec.remoteTable).thenReturn('accounts');
    when(() => local.fetchPending(spec, limit: any(named: 'limit')))
        .thenAnswer((_) async => [row()]);
    when(() => remote.fetchRemoteRows(
          table: 'accounts',
          ids: any(named: 'ids'),
        )).thenAnswer((_) async => [
          {'id': 't1', 'updated_at': '2026-07-25T00:00:00Z'},
        ]);

    final r = await build([spec])();

    expect(r.conflicts, 1);
    expect(r.resolvedByLww, 0);
    verify(() => local.markConflict(spec, ['t1'])).called(1);
    verifyNever(() => local.applyRemoteRow(any(), any()));
  });

  test('значения конфликта сериализуются: DateTime в ISO-строку', () async {
    final spec = _MockSpec();
    when(() => spec.idColumn).thenReturn('id');
    when(() => spec.updatedAtColumn).thenReturn('updated_at');
    when(() => spec.entityType).thenReturn('accounts');
    when(() => spec.remoteTable).thenReturn('accounts');
    when(() => local.fetchPending(spec, limit: any(named: 'limit')))
        .thenAnswer((_) async => [row()]);
    when(() => remote.fetchRemoteRows(
          table: 'accounts',
          ids: any(named: 'ids'),
        )).thenAnswer((_) async => [
          {
            'id': 't1',
            'updated_at': '2026-07-25T00:00:00Z',
            'nested': {'at': DateTime.utc(2026, 1, 1)},
            'list': [DateTime.utc(2026, 2, 1)],
          },
        ]);

    await build([spec])();

    final captured = verify(() => local.insertConflict(
          entityType: 'accounts',
          entityId: 't1',
          localValue: captureAny(named: 'localValue'),
          remoteValue: captureAny(named: 'remoteValue'),
        )).captured;
    final localValue = captured.first as Map;
    final remoteValue = captured.last as Map;
    expect(localValue['date'], '2026-07-15T00:00:00.000Z');
    expect((remoteValue['nested'] as Map)['at'], isA<String>());
    expect((remoteValue['list'] as List).first, isA<String>());
  });

  test('без локального updated_at сервер считается новее', () async {
    when(() => local.fetchPending(any(), limit: any(named: 'limit')))
        .thenAnswer((_) async => [row(updatedAt: null)]);
    when(() => remote.fetchRemoteRows(
          table: any(named: 'table'),
          ids: any(named: 'ids'),
        )).thenAnswer((_) async => [
          {'id': 't1', 'updated_at': '2026-07-25T00:00:00Z'},
        ]);

    final r = await build([txSpec])();

    expect(r.pushed, 0);
    expect(r.resolvedByLww, 1);
  });

  test('RemoteSchemaMissingException описывает таблицу и детали', () {
    const e = RemoteSchemaMissingException('accounts', 'PGRST205');

    expect(e.table, 'accounts');
    expect(e.details, 'PGRST205');
    expect(e.toString(), contains('accounts'));
    expect(e.toString(), contains('PGRST205'));
  });
}