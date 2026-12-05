import 'package:flutter_test/flutter_test.dart';
import 'package:budget_assistant/features/admin/domain/usecases/space_settings_usecases.dart';
import '../../../helpers/fake_admin_repository.dart';

/// Этап 24: ветки ошибок настроек пространства.
void main() {
  late FakeAdminRepository repo;

  setUp(() {
    repo = FakeAdminRepository();
    repo.error = Exception('db down');
  });

  test('смена названия: отказ репозитория пробрасывается', () async {
    await expectLater(
      UpdateSpaceIdentityUseCase(repo)(
        spaceId: 's1',
        actorId: 'u1',
        newName: 'Семья',
        newIconEmoji: '🏠',
        newIconColor: '#FF0000',
        oldName: 'Старое',
      ),
      throwsA(isA<Exception>()),
    );
  });

  test('смена лимита: отказ репозитория пробрасывается', () async {
    await expectLater(
      UpdateSpaceBudgetLimitUseCase(repo)(
        spaceId: 's1',
        actorId: 'u1',
        limitKopecks: 500000,
        oldLimitKopecks: null,
      ),
      throwsA(isA<Exception>()),
    );
  });
}