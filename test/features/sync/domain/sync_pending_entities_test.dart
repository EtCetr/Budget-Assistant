import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';
import 'package:mocktail/mocktail.dart';
import 'package:budget_assistant/features/sync/data/crypto/sync_payload_encryptor.dart';
import 'package:budget_assistant/features/sync/data/local/drift_sync_local_source.dart';
import 'package:budget_assistant/features/sync/data/remote/supabase_sync_gateway.dart';
import 'package:budget_assistant/features/sync/data/sync_table_spec.dart';
import 'package:budget_assistant/features/sync/domain/models/sync_models.dart';
import 'package:budget_assistant/features/sync/domain/usecases/sync_pending_entities_use_case.dart';

class _MockLocal extends Mock implements DriftSyncLocalSource {}

class _MockRemote extends Mock implements SupabaseSyncGateway {}

class _MockEncryptor extends Mock implements SyncPayloadEncryptor {}

/// Этап 24: конвейер синка pending-строк (ТОМ 7).
/// LWW для транзакций, конфликт для остальных сущностей,
/// группировка по spaceId, батчи по 50, отказ шифрования не роняет батч.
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
  late SyncPendingEntitiesUseCase useCase;
  const spec = SyncTableSpec.transactions;

  SyncPendingRow row({
    String id = 't1',
    String? spaceId = 's1',
    DateTime? updatedAt,
  }) =>
      SyncPendingRow(
        id: id,
        raw: {'id': id},
        updatedAt: updatedAt ?? DateTime.utc(2026, 7, 20),
        spaceId: spaceId,
      );

  setUp(() {
    local = _MockLocal();
    remote = _MockRemote();
    enc = _MockEncryptor();
    useCase = SyncPendingEntitiesUseCase(
      localSource: local,
      remoteGateway: remote,
      encryptor: enc,
      logger: Logger(level: Level.off),
      specs: [spec],
    );

    when(() => local.fetchPending(any(), limit: any(named: 'limit')))
        .thenAnswer((_) async => const []);
    when(() => remote.fetchRemoteRows(
          table: any(named: 'table'),
          ids: any(named: 'ids'),
        )).thenAnswer((_) async => const []);
    when(() => remote.upsertRows(
          table: any(named: 'table'),
          rows: any(named: 'rows'),
        )).thenAnswer((_) async {});
    when(() => enc.encryptRow(
          spec: any(named: 'spec'),
          row: any(named: 'row'),
          spaceId: any(named: 'spaceId'),
        )).thenAnswer((_) async => {'id': 't1'});
    when(() => enc.decryptRow(
          spec: any(named: 'spec'),
          remoteRow: any(named: 'remoteRow'),
          spaceId: any(named: 'spaceId'),
        )).thenAnswer((_) async => {'id': 't1'});
    when(() => local.markSynced(any(), any())).thenAnswer((_) async {});
    when(() => local.applyRemoteRow(any(), any())).thenAnswer((_) async {});
    when(() => local.markConflict(any(), any())).thenAnswer((_) async {});
    when(() => local.insertConflict(
          entityType: any(named: 'entityType'),
          entityId: any(named: 'entityId'),
          localValue: any(named: 'localValue'),
          remoteValue: any(named: 'remoteValue'),
        )).thenAnswer((_) async {});
  });

  test('нет pending-строк — нули и без обращения к серверу', () async {
    final r = await useCase();

    expect(r.pushed, 0);
    expect(r.conflicts, 0);
    expect(r.failed, 0);
    verifyNever(() => remote.fetchRemoteRows(
          table: any(named: 'table'),
          ids: any(named: 'ids'),
        ));
  });

  test('локальная запись новее — пуш и отметка synced', () async {
    when(() => local.fetchPending(any(), limit: any(named: 'limit')))
        .thenAnswer((_) async => [row()]);
    when(() => remote.fetchRemoteRows(
          table: any(named: 'table'),
          ids: any(named: 'ids'),
        )).thenAnswer((_) async => [
          {'id': 't1', 'updated_at': '2026-07-10T00:00:00Z'},
        ]);

    final r = await useCase();

    expect(r.pushed, 1);
    expect(r.failed, 0);
    verify(() => local.markSynced(any(), ['t1'])).called(1);
  });

  test('сервер новее для транзакции — LWW с записью конфликта', () async {
    when(() => local.fetchPending(any(), limit: any(named: 'limit')))
        .thenAnswer((_) async => [row()]);
    when(() => remote.fetchRemoteRows(
          table: any(named: 'table'),
          ids: any(named: 'ids'),
        )).thenAnswer((_) async => [
          {'id': 't1', 'updated_at': '2026-07-25T00:00:00Z'},
        ]);

    final r = await useCase();

    expect(r.resolvedByLww, 1);
    expect(r.pushed, 0);
    verify(() => local.applyRemoteRow(any(), any())).called(1);
    verify(() => local.insertConflict(
          entityType: any(named: 'entityType'),
          entityId: 't1',
          localValue: any(named: 'localValue'),
          remoteValue: any(named: 'remoteValue'),
        )).called(1);
  });

  test('LWW без spaceId не применяется — failed', () async {
    when(() => local.fetchPending(any(), limit: any(named: 'limit')))
        .thenAnswer((_) async => [row(spaceId: null)]);
    when(() => remote.fetchRemoteRows(
          table: any(named: 'table'),
          ids: any(named: 'ids'),
        )).thenAnswer((_) async => [
          {'id': 't1', 'updated_at': '2026-07-25T00:00:00Z'},
        ]);

    final r = await useCase();

    expect(r.failed, 1);
    expect(r.resolvedByLww, 0);
    verifyNever(() => local.applyRemoteRow(any(), any()));
  });

  test('отказ шифрования — failed, батч не отправляется', () async {
    when(() => local.fetchPending(any(), limit: any(named: 'limit')))
        .thenAnswer((_) async => [row()]);
    when(() => enc.encryptRow(
          spec: any(named: 'spec'),
          row: any(named: 'row'),
          spaceId: any(named: 'spaceId'),
        )).thenThrow(Exception('keystore down'));

    final r = await useCase();

    expect(r.failed, 1);
    expect(r.pushed, 0);
    verifyNever(() => remote.upsertRows(
          table: any(named: 'table'),
          rows: any(named: 'rows'),
        ));
  });

  test('пуш без spaceId пропускается — failed, шифрование не вызвано',
      () async {
    when(() => local.fetchPending(any(), limit: any(named: 'limit')))
        .thenAnswer((_) async => [row(spaceId: null)]);

    final r = await useCase();

    expect(r.failed, 1);
    verifyNever(() => enc.encryptRow(
          spec: any(named: 'spec'),
          row: any(named: 'row'),
          spaceId: any(named: 'spaceId'),
        ));
  });

  test('сбой отправки после повторов — failed по размеру батча', () async {
    when(() => local.fetchPending(any(), limit: any(named: 'limit')))
        .thenAnswer((_) async => [row()]);
    when(() => remote.upsertRows(
          table: any(named: 'table'),
          rows: any(named: 'rows'),
        )).thenThrow(Exception('network'));

    final r = await useCase();

    expect(r.failed, 1);
    expect(r.pushed, 0);
    verifyNever(() => local.markSynced(any(), any()));
  }, timeout: const Timeout(Duration(seconds: 30)));
}