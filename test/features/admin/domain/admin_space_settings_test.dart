import 'package:flutter_test/flutter_test.dart';
import 'package:budget_assistant/features/admin/domain/entities/admin_entities.dart';
import 'package:budget_assistant/features/admin/domain/usecases/space_settings_usecases.dart';
import '../../../helpers/fake_admin_repository.dart';

/// Этап 24: настройки пространства (ТЗ 6.3.36.3/5/6).
/// Название 1-50 символов; лимит null = выключен, иначе 1 тыс — 100 млн ₽.
/// encryption_salt не трогаем (проверяется в репозитории).
void main() {
  late FakeAdminRepository repo;
  late UpdateSpaceIdentityUseCase identity;
  late UpdateSpaceBudgetLimitUseCase budget;

  setUp(() {
    repo = FakeAdminRepository();
    identity = UpdateSpaceIdentityUseCase(repo);
    budget = UpdateSpaceBudgetLimitUseCase(repo);
  });

  group('Название и иконка', () {
    Future<void> rename(String name) => identity(
          spaceId: 's1',
          actorId: 'u1',
          newName: name,
          newIconEmoji: '🏠',
          newIconColor: '#FF0000',
          oldName: 'Старое имя',
        );

    test('пустое название отклоняется без записи', () async {
      await expectLater(rename('   '), throwsA(isA<AdminFailure>()));
      expect(repo.identityUpdates, isEmpty);
    });

    test('название длиннее 50 символов отклоняется', () async {
      await expectLater(rename('А' * 51), throwsA(isA<AdminFailure>()));
      expect(repo.identityUpdates, isEmpty);
    });

    test('название обрезается и пробрасывается с иконкой', () async {
      await rename('  Семья Иванова  ');

      final u = repo.identityUpdates.single;
      expect(u.name, 'Семья Иванова');
      expect(u.emoji, '🏠');
      expect(u.color, '#FF0000');
    });

    test('название ровно 50 символов допустимо', () async {
      await rename('А' * 50);

      expect(repo.identityUpdates.single.name.length, 50);
    });
  });

  group('Семейный лимит', () {
    Future<void> setLimit(int? kopecks) => budget(
          spaceId: 's1',
          actorId: 'u1',
          limitKopecks: kopecks,
          oldLimitKopecks: 500000,
        );

    test('null выключает лимит', () async {
      await setLimit(null);

      expect(repo.budgetUpdates.single, isNull);
    });

    test('ниже 1 000 ₽ отклоняется без записи', () async {
      await expectLater(setLimit(99999), throwsA(isA<AdminFailure>()));
      expect(repo.budgetUpdates, isEmpty);
    });

    test('выше 100 000 000 ₽ отклоняется', () async {
      await expectLater(setLimit(10000000001), throwsA(isA<AdminFailure>()));
      expect(repo.budgetUpdates, isEmpty);
    });

    test('нижняя граница 1 000 ₽ допустима', () async {
      await setLimit(UpdateSpaceBudgetLimitUseCase.minKopecks);

      expect(repo.budgetUpdates.single, 100000);
    });

    test('верхняя граница 100 000 000 ₽ допустима', () async {
      await setLimit(UpdateSpaceBudgetLimitUseCase.maxKopecks);

      expect(repo.budgetUpdates.single, 10000000000);
    });

    test('ошибка репозитория пробрасывается', () async {
      repo.error = Exception('db down');

      await expectLater(setLimit(500000), throwsA(isA<Exception>()));
    });
  });

  group('Строки настроек и статистики', () {
    test('watch настроек делегируется', () async {
      repo.spaceSettings = SpaceSettingsRow(
        id: 's1',
        name: 'Семья',
        iconEmoji: '🏠',
        iconColor: '#FF0000',
        monthlyBudgetLimit: 1000000,
        createdAt: DateTime.utc(2026),
        syncStatus: 'pending',
      );

      final row = await repo.watchSpaceSettings('s1').first;

      expect(row!.monthlyBudgetLimit, 1000000);
    });

    test('watch статистики делегируется', () async {
      repo.spaceStats = const SpaceStatsRow(
        accountsCount: 2,
        transactionsCount: 10,
        familyBalanceKopecks: 500000,
      );

      final row = await repo.watchSpaceStats('s1').first;

      expect(row.accountsCount, 2);
      expect(row.familyBalanceKopecks, 500000);
    });
  });
}