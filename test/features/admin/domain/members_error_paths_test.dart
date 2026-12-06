import 'package:flutter_test/flutter_test.dart';
import 'package:budget_assistant/features/admin/domain/entities/admin_entities.dart';
import 'package:budget_assistant/features/admin/domain/usecases/members_usecases.dart';
import '../../../helpers/fake_admin_repository.dart';

/// Этап 24: ветки ошибок делегаций управления участниками.
/// UseCase только логирует и пробрасывает отказ репозитория.
void main() {
  late FakeAdminRepository repo;
  final admin = makeMember(id: 'm1', userId: 'u1', role: MemberRole.admin);
  final target = makeMember(id: 'm2', userId: 'u2');

  setUp(() {
    repo = FakeAdminRepository();
    repo.error = Exception('db down');
  });

  test('возобновление: отказ пробрасывается', () async {
    await expectLater(
      ResumeMemberUseCase(repo)(
        spaceId: 's1',
        actorId: 'u1',
        target: target,
      ),
      throwsA(isA<Exception>()),
    );
  });

  test('удаление: отказ пробрасывается', () async {
    await expectLater(
      RemoveMemberUseCase(repo)(
        spaceId: 's1',
        actorId: 'u1',
        target: target,
      ),
      throwsA(isA<Exception>()),
    );
  });

  test('передача роли: отказ пробрасывается', () async {
    await expectLater(
      TransferAdminRoleUseCase(repo)(
        spaceId: 's1',
        actorId: 'u1',
        from: admin,
        to: target,
      ),
      throwsA(isA<Exception>()),
    );
  });

  test('напоминание: отказ пробрасывается', () async {
    await expectLater(
      SendReminderUseCase(repo)(
        spaceId: 's1',
        actorId: 'u1',
        target: target,
      ),
      throwsA(isA<Exception>()),
    );
  });
}