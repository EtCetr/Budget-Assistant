// lib/features/accounts/domain/usecases/calculate_net_worth_usecase.dart
import 'package:drift/drift.dart';
import 'package:budget_assistant/core/database/app_database.dart';
import 'package:budget_assistant/core/errors/failures.dart';
import 'package:budget_assistant/core/utils/result.dart';
import 'package:logger/logger.dart';
import '../repositories/account_repository.dart';

/// Net Worth = Активы − Обязательства + Капитал по ипотеке
///             + Виртуальные копилки (ТОМ 4 §5.2).
///
/// Этап 24.9:
/// - D24-168: виртуальные копилки (linked_account_id IS NULL) добавляются;
///   привязанные НЕ добавляются — их деньги уже на счёте.
/// - D24-169: архивные счета исключены; системные остаются.
///
/// БД подключается необязательным параметром (прецедент D23.6-5/D24-4);
/// недоступность копеек не отменяет расчёт по счетам.
class CalculateNetWorthUseCase {
  final AccountRepository _repository;
  final Logger _logger;
  final AppDatabase? _dbOverride;

  CalculateNetWorthUseCase({
    required AccountRepository repository,
    required Logger logger,
    AppDatabase? db,
  })  : _repository = repository,
        _logger = logger,
        _dbOverride = db;

  AppDatabase get _db => _dbOverride ?? AppDatabase();

  Future<Result<int>> execute(String userId) async {
    try {
      final accounts = await _repository.getAccountsByUserId(userId);
      int netWorth = 0;

      // 1. Активы (без ипотек и кредитов), архивные исключены.
      for (final account in accounts) {
        if (account.isArchived) continue;
        if (account.accountType != 'mortgage' && account.accountType != 'loan') {
          netWorth += account.currentBalance;
        }
      }

      // 2. Ипотека: стоимость минус остаток долга. Кредит: вычитаем.
      for (final account in accounts) {
        if (account.isArchived) continue;
        if (account.accountType == 'mortgage') {
          final mortgage = await _repository.getMortgageByAccountId(account.id);
          if (mortgage != null) {
            final equity = mortgage.propertyValue - account.currentBalance;
            netWorth += equity;
            _logger.d('Mortgage ${account.id}: property=${mortgage.propertyValue}, '
                'loan=${account.currentBalance}, equity=$equity');
          }
        } else if (account.accountType == 'loan') {
          netWorth -= account.currentBalance;
        }
      }

      // 3. Виртуальные копилки.
      netWorth += await _virtualGoalsKopecks(userId);

      _logger.i('Net Worth calculated for user $userId: $netWorth kopecks');
      return Result.success(netWorth);
    } catch (e, stackTrace) {
      _logger.e('CalculateNetWorthUseCase failed', error: e, stackTrace: stackTrace);
      return Result.failure(Failure.database(e.toString(), stackTrace));
    }
  }

  Future<int> _virtualGoalsKopecks(String userId) async {
    try {
      final row = await _db.customSelect(
        'SELECT COALESCE(SUM(current_amount), 0) AS total FROM savings_goals '
        'WHERE user_id = ? AND linked_account_id IS NULL AND is_archived = 0',
        variables: [Variable.withString(userId)],
      ).getSingle();
      return row.read<int>('total');
    } catch (e) {
      _logger.w('Virtual savings goals skipped: $e');
      return 0;
    }
  }
}