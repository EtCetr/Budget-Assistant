import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:budget_assistant/core/enums/transaction_enums.dart';
import 'package:budget_assistant/core/ports/clock_port.dart';
import 'package:budget_assistant/features/transactions/domain/models/transaction.dart';
import 'package:budget_assistant/features/transactions/domain/services/sync_lock_service.dart';

class _MockClock extends Mock implements ClockPort {}

/// Этап 24: блокировка синхронизации крупных трат.
/// Часы монотонные (SystemClock.elapsedRealtime), поэтому перевод
/// времени пользователем НЕ снимает блокировку.
Transaction _tx({int? startedAt, int? durationMs}) => Transaction(
      id: 't1',
      accountId: 'a1',
      userId: 'u1',
      date: DateTime.utc(2026, 7, 15),
      amount: 500000,
      type: TransactionType.expense,
      syncLockedStartedAt: startedAt,
      syncLockedDurationMs: durationMs,
      createdAt: DateTime.utc(2026, 7, 15),
      updatedAt: DateTime.utc(2026, 7, 15),
    );

void main() {
  late _MockClock clock;
  late SyncLockService service;

  setUp(() {
    clock = _MockClock();
    service = SyncLockService(clock);
    when(() => clock.elapsedRealtimeMs()).thenAnswer((_) async => 10000);
  });

  group('isLocked', () {
    test('без блокировки — синхронизировать можно', () async {
      expect(await service.isLocked(_tx()), isFalse);
      verifyNever(() => clock.elapsedRealtimeMs());
    });

    test('только начало без длительности — не заблокировано', () async {
      expect(await service.isLocked(_tx(startedAt: 5000)), isFalse);
    });

    test('только длительность без начала — не заблокировано', () async {
      expect(await service.isLocked(_tx(durationMs: 60000)), isFalse);
    });

    test('внутри окна — заблокировано', () async {
      final tx = _tx(startedAt: 5000, durationMs: 60000);

      expect(await service.isLocked(tx), isTrue);
    });

    test('окно истекло — разблокировано', () async {
      final tx = _tx(startedAt: 5000, durationMs: 4000);

      expect(await service.isLocked(tx), isFalse);
    });

    test('ровно на границе окна — уже разблокировано', () async {
      final tx = _tx(startedAt: 5000, durationMs: 5000);

      expect(await service.isLocked(tx), isFalse);
    });

    test('перевод часов назад не снимает блокировку', () async {
      // Монотонные часы «отмотались» назад относительно старта —
      // окно всё ещё не истекло.
      when(() => clock.elapsedRealtimeMs()).thenAnswer((_) async => 1000);
      final tx = _tx(startedAt: 5000, durationMs: 60000);

      expect(await service.isLocked(tx), isTrue);
    });
  });

  group('remainingLockTime', () {
    test('без блокировки — нулевой остаток', () async {
      expect(await service.remainingLockTime(_tx()), Duration.zero);
    });

    test('внутри окна — остаток в миллисекундах', () async {
      final tx = _tx(startedAt: 5000, durationMs: 60000);

      expect(
        await service.remainingLockTime(tx),
        const Duration(milliseconds: 55000),
      );
    });

    test('окно истекло — нулевой остаток, не отрицательный', () async {
      final tx = _tx(startedAt: 5000, durationMs: 1000);

      expect(await service.remainingLockTime(tx), Duration.zero);
    });
  });
}