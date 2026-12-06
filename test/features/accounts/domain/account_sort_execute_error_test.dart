import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';
import 'package:budget_assistant/features/accounts/domain/usecases/update_account_sort_order_usecase.dart';
import '../../../helpers/fake_account_repository.dart';

/// Этап 24: отказ одиночной сортировки счёта превращается в Failure.
void main() {
  test('execute: отказ репозитория даёт Failure', () async {
    final repo = FakeAccountRepository()..error = Exception('db down');

    final r = await UpdateAccountSortOrderUseCase(
      repository: repo,
      logger: Logger(level: Level.off),
    ).execute(accountId: 'a1', sortOrder: 2);

    expect(r.when(success: (_) => false, failure: (_) => true), isTrue);
    expect(repo.sortUpdates, isEmpty);
  });
}