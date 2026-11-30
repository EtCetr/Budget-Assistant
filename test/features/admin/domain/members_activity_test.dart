import 'package:flutter_test/flutter_test.dart';
import 'package:budget_assistant/features/admin/domain/entities/admin_entities.dart';
import 'package:budget_assistant/features/admin/domain/usecases/members_activity_usecases.dart';

/// Этап 24: экран активности участников (ТЗ 6.3.34).
/// Фильтрация и GROUP BY — в SQL; здесь только математика и статусы.
MemberInfo _member({
  String userId = 'u1',
  MemberRole role = MemberRole.member,
  MemberStatus status = MemberStatus.active,
  DateTime? lastActiveAt,
}) =>
    MemberInfo(
      id: 'm-$userId',
      spaceId: 's1',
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

void main() {
  group('ActivityPeriod', () {
    test('четыре периода с числом дней', () {
      expect(ActivityPeriod.values.map((p) => p.days).toList(),
          [7, 30, 90, 365]);
      expect(ActivityPeriod.week.label, 'Неделя');
      expect(ActivityPeriod.month.labelAcc, 'месяц');
    });

    test('sinceEpoch = now минус дни периода, в секундах', () {
      final now = DateTime.utc(2026, 7, 15, 12);

      final epoch = ActivityPeriod.week.sinceEpoch(now);

      expect(
        epoch,
        now.subtract(const Duration(days: 7)).millisecondsSinceEpoch ~/ 1000,
      );
    });
  });

  group('CalculateOverallActivityUseCase', () {
    const useCase = CalculateOverallActivityUseCase();

    test('суммирует операции и делит на дни периода', () {
      final r = useCase(
        dayRows: const [
          DayUserCountRow(day: '2026-07-01', userId: 'u1', count: 10),
          DayUserCountRow(day: '2026-07-01', userId: 'u2', count: 5),
          DayUserCountRow(day: '2026-07-02', userId: 'u1', count: 5),
        ],
        activeMembers: 2,
        totalMembers: 4,
        daysInPeriod: 10,
      );

      expect(r.totalTransactions, 20);
      expect(r.averagePerDay, 2.0);
      expect(r.activeMembers, 2);
      expect(r.totalMembers, 4);
      expect(r.activePercent, 50);
    });

    test('нулевой период делится на 1 (без деления на ноль)', () {
      final r = useCase(
        dayRows: const [
          DayUserCountRow(day: '2026-07-01', userId: 'u1', count: 7),
        ],
        activeMembers: 1,
        totalMembers: 1,
        daysInPeriod: 0,
      );

      expect(r.averagePerDay, 7.0);
    });

    test('процент активных округляется', () {
      final r = useCase(
        dayRows: const [],
        activeMembers: 1,
        totalMembers: 3,
        daysInPeriod: 30,
      );

      expect(r.activePercent, 33);
    });

    test('нет участников — процент 0', () {
      final r = useCase(
        dayRows: const [],
        activeMembers: 0,
        totalMembers: 0,
        daysInPeriod: 30,
      );

      expect(r.activePercent, 0);
      expect(r.totalTransactions, 0);
      expect(r.averagePerDay, 0);
    });
  });

  group('BuildActivityChartUseCase', () {
    const useCase = BuildActivityChartUseCase();
    final today = DateTime(2026, 7, 15, 23);

    test('всегда 30 дней, последний — сегодня', () {
      final chart = useCase(const [], today);

      expect(chart.length, 30);
      expect(chart.last.day, '2026-07-15');
      expect(chart.first.day, '2026-06-16');
      expect(chart.last.dayOfMonth, 15);
    });

    test('день без данных — пустая карта и нулевой итог', () {
      final chart = useCase(const [], today);

      expect(chart.first.perUser, isEmpty);
      expect(chart.first.total, 0);
    });

    test('данные раскладываются по дням и участникам', () {
      final chart = useCase(const [
        DayUserCountRow(day: '2026-07-15', userId: 'u1', count: 3),
        DayUserCountRow(day: '2026-07-15', userId: 'u2', count: 2),
        DayUserCountRow(day: '2026-07-14', userId: 'u1', count: 1),
      ], today);

      expect(chart.last.total, 5);
      expect(chart.last.perUser, {'u1': 3, 'u2': 2});
      expect(chart[28].total, 1);
    });

    test('данные вне окна 30 дней не попадают в график', () {
      final chart = useCase(const [
        DayUserCountRow(day: '2026-01-01', userId: 'u1', count: 99),
      ], today);

      expect(chart.every((d) => d.total == 0), isTrue);
    });
  });

  group('GetTopActiveMembersUseCase', () {
    const useCase = GetTopActiveMembersUseCase();
    final members = [
      _member(userId: 'u1'),
      _member(userId: 'u2', role: MemberRole.admin),
      _member(userId: 'u3'),
      _member(userId: 'u4'),
    ];

    test('топ-3 по убыванию с процентом', () {
      final top = useCase(const [
        UserCountRow(userId: 'u1', count: 10),
        UserCountRow(userId: 'u2', count: 50),
        UserCountRow(userId: 'u3', count: 30),
        UserCountRow(userId: 'u4', count: 10),
      ], members);

      expect(top.length, 3);
      expect(top.map((m) => m.userId).toList(), ['u2', 'u3', 'u1']);
      expect(top.first.percent, 50);
      expect(top.first.role, MemberRole.admin);
    });

    test('неизвестный участник пропускается', () {
      final top = useCase(const [
        UserCountRow(userId: 'ghost', count: 100),
        UserCountRow(userId: 'u1', count: 5),
      ], members);

      expect(top.map((m) => m.userId).toList(), ['u1']);
      expect(top.single.percent, 5);
    });

    test('нулевая активность в топ не попадает', () {
      final top = useCase(const [
        UserCountRow(userId: 'u1', count: 0),
        UserCountRow(userId: 'u2', count: 4),
      ], members);

      expect(top.map((m) => m.userId).toList(), ['u2']);
    });

    test('нет операций — пустой топ', () {
      expect(useCase(const [], members), isEmpty);
    });
  });

  group('GetActivityStatusUseCase', () {
    const useCase = GetActivityStatusUseCase();
    final now = DateTime.utc(2026, 7, 15, 12);

    test('вышедший участник — left независимо от активности', () {
      final m = _member(status: MemberStatus.left, lastActiveAt: now);

      expect(useCase(m, now), ActivityStatus.left);
    });

    test('без синхронизаций — inactive', () {
      expect(useCase(_member(), now), ActivityStatus.inactive);
      expect(useCase.lastSyncLabel(_member(), now), 'нет синхронизаций');
    });

    test('меньше 5 минут — online', () {
      final m = _member(
        lastActiveAt: now.subtract(const Duration(minutes: 2)),
      );

      expect(useCase(m, now), ActivityStatus.online);
      expect(useCase.lastSyncLabel(m, now), '2 мин назад');
    });

    test('границы: час — recent, 3 дня — old, 20 дней — inactive', () {
      expect(
        useCase(_member(lastActiveAt: now.subtract(const Duration(hours: 3))),
            now),
        ActivityStatus.recent,
      );
      expect(
        useCase(_member(lastActiveAt: now.subtract(const Duration(days: 3))),
            now),
        ActivityStatus.old,
      );
      expect(
        useCase(_member(lastActiveAt: now.subtract(const Duration(days: 20))),
            now),
        ActivityStatus.inactive,
      );
    });

    test('подписи последней синхронизации', () {
      expect(
        useCase.lastSyncLabel(
          _member(lastActiveAt: now.subtract(const Duration(seconds: 20))),
          now,
        ),
        'только что',
      );
      expect(
        useCase.lastSyncLabel(
          _member(lastActiveAt: now.subtract(const Duration(hours: 5))),
          now,
        ),
        '5 ч назад',
      );
      expect(
        useCase.lastSyncLabel(
          _member(lastActiveAt: now.subtract(const Duration(days: 4))),
          now,
        ),
        '4 дн назад',
      );
    });
  });
}