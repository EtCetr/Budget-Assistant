import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';
import 'package:budget_assistant/features/accounts/domain/usecases/update_account_sort_order_usecase.dart';
import '../../../helpers/fake_account_repository.dart';

/// Этап 24: отказ ПАКЕТНОЙ сортировки счетов.
/// Строки 50/55 покрытия — это catch у executeBatch, а не у execute:
/// execute заканчивается раньше (проверено подсчётом строк файла).
void main() {
  test('executeBatch: отказ репозитория даёт Failure без записей', () async {
    final repo = FakeAccountRepository()..error = Exception('db down');

    final r = await UpdateAccountSortOrderUseCase(
      repository: repo,
      logger: Logger(level: Level.off),
    ).executeBatch(orderedAccountIds: ['a1', 'a2', 'a3']);

    expect(r.when(success: (_) => false, failure: (_) => true), isTrue);
    expect(repo.sortUpdates, isEmpty);
  });
}