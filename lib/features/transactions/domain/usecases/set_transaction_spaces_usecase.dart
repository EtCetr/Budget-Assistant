import 'package:drift/drift.dart';
import 'package:logger/logger.dart';
import 'package:budget_assistant/core/database/app_database.dart';
import 'add_transaction_copies_usecase.dart';

/// Этап 23.6 (D23.6-3): long-press «Пространство» — привести группу копий
/// к желаемому составу (добавить / переместить / убрать).
/// Пустой состав запрещён (последнюю копию удалить нельзя).
///
/// Этап 24.9 (D24-172): удалена недостижимая ветка присвоения нового
/// copy_group_id одиночной операции (D24-132) — при gid == null список
/// remaining всегда пуст, условие length <= 1 истинно всегда.
/// Группа создаётся в AddTransactionCopiesUseCase.
class SetTransactionSpacesUseCase {
  SetTransactionSpacesUseCase({
    required AppDatabase db,
    required Logger logger,
    required AddTransactionCopiesUseCase addCopies,
  })  : _db = db,
        _logger = logger,
        _addCopies = addCopies;

  final AppDatabase _db;
  final Logger _logger;
  final AddTransactionCopiesUseCase _addCopies;

  Future<void> call({
    required String transactionId,
    required bool personal,
    required Set<String> spaceIds,
    required String userId,
  }) async {
    try {
      if (!personal && spaceIds.isEmpty) {
        throw ArgumentError('Нельзя убрать операцию из всех пространств');
      }

      final source = await (_db.select(_db.transactions)
            ..where((t) => t.id.equals(transactionId)))
          .getSingleOrNull();
      if (source == null) return;

      final gid = source.copyGroupId;
      final group = gid == null
          ? [source]
          : await (_db.select(_db.transactions)
                ..where((t) => t.copyGroupId.equals(gid)))
              .get();

      final presentSpaces = group
          .where((r) => r.spaceId != null)
          .map((r) => r.spaceId!)
          .toSet();

      // Добавить недостающие копии.
      final toAdd = spaceIds.difference(presentSpaces).toList();
      if (toAdd.isNotEmpty) {
        await _addCopies(
          transactionId: transactionId,
          spaceIds: toAdd,
          userId: userId,
        );
      }

      // Убрать лишние.
      final toRemoveSpaces = presentSpaces.difference(spaceIds);
      for (final r in group) {
        final isPersonalRow = r.spaceId == null;
        final remove = isPersonalRow ? !personal : toRemoveSpaces.contains(r.spaceId);
        if (!remove) continue;
        await (_db.delete(_db.transactionSplits)
              ..where((s) => s.transactionId.equals(r.id)))
            .go();
        await (_db.delete(_db.transactions)..where((t) => t.id.equals(r.id))).go();
      }

      // Осталась одна копия — группа не нужна.
      final remaining = gid == null
          ? <TransactionDb>[]
          : await (_db.select(_db.transactions)
                ..where((t) => t.copyGroupId.equals(gid)))
              .get();
      if (remaining.length <= 1) {
        for (final r in remaining) {
          await (_db.update(_db.transactions)..where((t) => t.id.equals(r.id)))
              .write(const TransactionsCompanion(copyGroupId: Value(null)));
        }
      }
    } catch (e, st) {
      _logger.e('SetTransactionSpaces failed', error: e, stackTrace: st);
      rethrow;
    }
  }
}