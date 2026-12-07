// lib/features/accounts/domain/repositories/account_repository.dart
import '../entities/account.dart';
import '../entities/mortgage.dart';
import 'package:budget_assistant/core/utils/result.dart';

/// Этап 24.9 (D24-171): getOrCreateSystemAccount УДАЛён.
/// Метод писал userId = '' (нарушение FK) и не использовался:
/// виртуальные цели пополняются с выбранного счёта (D12-3).
abstract class AccountRepository {
  Future<List<Account>> getAccountsByUserId(String userId);
  Future<void> insertAccount(Account account);
  Future<void> updateAccountSortOrder(String accountId, int? sortOrder);
  Future<Account?> getSystemAccountByType(String accountType);
  Future<Mortgage?> getMortgageByAccountId(String accountId);
  Future<void> insertMortgage(Mortgage mortgage);
  Future<void> ensureLocalUser(String userId, {String email = ''});
  Future<void> deleteAccount(String accountId);
  Future<Result<void>> updateAccount({
    required String accountId,
    required String bankName,
    required String customName,
    required String accountType,
    required String currency,
    required int currentBalance,
    String? cardNumberMask,
    int? creditLimit,
  });
}