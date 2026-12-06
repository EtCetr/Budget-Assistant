import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';
import 'package:mocktail/mocktail.dart';
import 'package:budget_assistant/core/database/app_database.dart';
import 'package:budget_assistant/core/enums/transaction_enums.dart';
import 'package:budget_assistant/core/errors/result.dart';
import 'package:budget_assistant/features/transactions/domain/entities/transaction_ui_model.dart';
import 'package:budget_assistant/features/transactions/domain/models/transaction.dart';
import 'package:budget_assistant/features/transactions/domain/repositories/transactions_log_repository.dart';
import 'package:budget_assistant/features/transactions/domain/repositories/transactions_repository.dart';
import 'package:budget_assistant/features/transactions/domain/usecases/add_transaction_copies_usecase.dart';
import 'package:budget_assistant/features/transactions/domain/usecases/delete_transaction_usecase.dart';
import 'package:budget_assistant/features/transactions/domain/usecases/mark_as_refund_usecase.dart';
import 'package:budget_assistant/features/transactions/domain/usecases/set_transaction_spaces_usecase.dart';
import '../../../helpers/sqlite_probe.dart';
import '../../../helpers/test_db.dart';

class _MockLogRepo extends Mock implements TransactionsLogRepository {}

class _MockTxRepo extends Mock implements TransactionsRepository {}

class _MockAddCopies extends Mock implements AddTransactionCopiesUseCase {}

/// Этап 24: ветки ошибок сторно, удаления и состава пространств.
/// Отказ пропагации на копию НЕ отменяет основное сторно (D23.8-3),
/// отказ удаления копий НЕ отменяет удаление операции (D23.6-5).
TransactionUiModel _ui(String id) => TransactionUiModel(
      id: id,
      userId: kUserId,
      spaceId: null,
      accountId: kAccountId,
      categoryId: 'c1',
      type: TransactionType.expense,
      amountKopecks: 10000,
      currencyCode: 'RUB',
      date: DateTime.utc(2026, 7, 15),
      merchantName: null,
      comment: null,
      receiptId: null,
      isSplit: false,
      auditStatus: AuditStatus.verified,
      syncStatus: SyncStatus.pending,
      categoryName: 'Продукты',
      categoryColorHex: '#FF0000',
      memberDisplayName: null,
      memberColorHex: null,
    );

Transaction _tx(String id) => Transaction(
      id: id,
      accountId: kAccountId,
      userId: kUserId,
      date: DateTime.utc(2026, 7, 15),
      amount: 10000,
      type: TransactionType.expense,
      createdAt: DateTime.utc(2026, 7, 15),
      updatedAt: DateTime.utc(2026, 7, 15),
    );

void main() {
  final skip = sqliteSkipReason();

  setUpAll(() {
    registerFallbackValue(<String>[]);
  });

  group('Ошибки сторно и удаления (in-memory)', () {
    late AppDatabase db;
    late TestSeed seed;
    late _MockLogRepo logRepo;
    late _MockTxRepo txRepo;
    late Logger logger;

    setUp(() async {
      db = openTestDb();
      seed = TestSeed(db);
      await seed.base();
      logRepo = _MockLogRepo();
      txRepo = _MockTxRepo();
      logger = Logger(level: Level.off);
      when(() => logRepo.createCompensatingIncome(any()))
          .thenAnswer((_) async {});
    });

    tearDown(() async {
      await db.close();
    });

    Future<void> tx(String id, {String? groupId}) =>
        db.into(db.transactions).insert(TransactionsCompanion.insert(
              id: id,
              accountId: kAccountId,
              userId: kUserId,
              date: DateTime.utc(2026, 7, 15, 12),
              amount: 10000,
              type: TransactionType.expense,
              copyGroupId: Value(groupId),
              createdAt: DateTime.utc(2026, 7, 15),
              updatedAt: DateTime.utc(2026, 7, 15),
            ));

    Future<void> drop(String table) async {
      await db.customStatement('PRAGMA foreign_keys = OFF');
      await db.customStatement('DROP TABLE IF EXISTS $table');
    }

    test('сторно: отказ репозитория превращается в Error', () async {
      await tx('t1');
      when(() => logRepo.createCompensatingIncome(any()))
          .thenThrow(Exception('db down'));

      final r = await MarkAsRefundUseCase(logRepo, db: db)(_ui('t1'));

      expect(r, isA<Error<void>>());
    });

    test('сторно: отказ на копии не отменяет основное сторно', () async {
      await tx('t1', groupId: 'g1');
      await tx('t2', groupId: 'g1');
      when(() => logRepo.createCompensatingIncome('t1'))
          .thenAnswer((_) async {});
      when(() => logRepo.createCompensatingIncome('t2'))
          .thenThrow(Exception('copy failed'));

      final r = await MarkAsRefundUseCase(logRepo, db: db)(_ui('t1'));

      expect(r, isA<Success<void>>());
      verify(() => logRepo.createCompensatingIncome('t1')).called(1);
      verify(() => logRepo.createCompensatingIncome('t2')).called(1);
    });

    test('удаление: отказ репозитория превращается в Error', () async {
      when(() => txRepo.getTransactionById(any()))
          .thenThrow(Exception('db down'));

      final r = await DeleteTransactionUseCase(
        repository: txRepo,
        logger: logger,
        db: db,
      )(id: 't1', userId: kUserId);

      expect(r, isA<Error<void>>());
    });

    test('удаление: отказ удаления копий не отменяет основную операцию',
        () async {
      await tx('t1', groupId: 'g1');
      when(() => txRepo.getTransactionById('t1'))
          .thenAnswer((_) async => _tx('t1'));
      when(() => txRepo.deleteTransaction(any(), any()))
          .thenAnswer((_) async => 1);
      await drop('transaction_splits');

      final r = await DeleteTransactionUseCase(
        repository: txRepo,
        logger: logger,
        db: db,
      )(id: 't1', userId: kUserId);

      expect(r, isA<Success<void>>());
      verify(() => txRepo.deleteTransaction('t1', kUserId)).called(1);
    });

    test('состав пространств: одиночная операция без группы не роняет вызов',
        () async {
      await tx('t1');
      final addCopies = _MockAddCopies();
      when(() => addCopies(
            transactionId: any(named: 'transactionId'),
            spaceIds: any(named: 'spaceIds'),
            userId: any(named: 'userId'),
          )).thenAnswer((_) async => 0);

      await SetTransactionSpacesUseCase(
        db: db,
        logger: logger,
        addCopies: addCopies,
      )(
        transactionId: 't1',
        personal: true,
        spaceIds: const <String>{},
        userId: kUserId,
      );

      final row = await (db.select(db.transactions)
            ..where((t) => t.id.equals('t1')))
          .getSingle();
      expect(row.copyGroupId, isNull);
      verifyNever(() => addCopies(
            transactionId: any(named: 'transactionId'),
            spaceIds: any(named: 'spaceIds'),
            userId: any(named: 'userId'),
          ));
    });
  }, skip: skip);
}