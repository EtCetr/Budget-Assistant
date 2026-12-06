import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';
import 'package:mocktail/mocktail.dart';
import 'package:budget_assistant/core/database/app_database.dart';
import 'package:budget_assistant/features/import/domain/entities/parsed_row.dart';
import 'package:budget_assistant/features/import/domain/entities/secrecy_candidate.dart';
import 'package:budget_assistant/features/import/domain/usecases/apply_secrecy_mode_usecase.dart';
import 'package:budget_assistant/features/import/domain/usecases/check_secrecy_mode_usecase.dart';
import 'package:budget_assistant/features/import/domain/usecases/detect_duplicates_usecase.dart';
import 'package:budget_assistant/features/import/domain/usecases/detect_gift_candidate_usecase.dart';
import 'package:budget_assistant/features/import/domain/usecases/detect_transfers_usecase.dart';
import '../../../helpers/sqlite_probe.dart';
import '../../../helpers/test_db.dart';

class _MockRow extends Mock implements ParsedRow {}

class _MockCandidate extends Mock implements SecrecyCandidate {}

/// Этап 24 (D24-154): отказы в конвейере импорта гасятся — импорт
/// не должен ронять экран проверки. Отказ инъектируется DROP TABLE
/// либо моком строки (первый читаемый геттер).
///
/// ВАЖНО (D24-157): helper, который сам стабит моки, НЕЛЬЗЯ вызывать
/// внутри when(...)/thenReturn(...): mocktail уже в режиме стабинга и
/// бросает «Cannot call when within a stub response», а флаг остаётся
/// взведённым и роняет все последующие тесты файла.
ParsedRow _row({
  int amount = -10000,
  String merchant = 'Пятёрочка',
  DateTime? date,
}) {
  final r = _MockRow();
  when(() => r.rowIndex).thenReturn(0);
  when(() => r.amountKopecks).thenReturn(amount);
  when(() => r.merchantName).thenReturn(merchant);
  when(() => r.date).thenReturn(date ?? DateTime.utc(2026, 7, 15, 12));
  when(() => r.bankCategory).thenReturn(null);
  return r;
}

void main() {
  final skip = sqliteSkipReason();

  group('Отказы импорта (in-memory)', () {
    late AppDatabase db;
    late TestSeed seed;
    late Logger logger;

    setUp(() async {
      db = openTestDb();
      seed = TestSeed(db);
      await seed.base();
      await db.appSettingsDao.getForUser(kUserId);
      logger = Logger(level: Level.off);
    });

    tearDown(() async {
      await db.close();
    });

    Future<void> drop(String table) async {
      await db.customStatement('PRAGMA foreign_keys = OFF');
      await db.customStatement('DROP TABLE IF EXISTS $table');
    }

    test('применение секретности: отказ БД возвращает false', () async {
      final row = _row();
      final candidate = _MockCandidate();
      when(() => candidate.transaction).thenReturn(row);
      when(() => candidate.relatedHolidayDate)
          .thenReturn(DateTime.utc(2026, 7, 20));
      when(() => candidate.selectedCategoryId).thenReturn('c1');
      await drop('transactions');

      final ok = await ApplySecrecyModeUseCase(db: db, logger: logger)(
        selected: [candidate],
        transactionIdByRowIndex: const {0: 't1'},
      );

      expect(ok, isFalse);
    });

    test('детект дублей: отказ БД даёт пустой результат', () async {
      final row = _row();
      await drop('transactions');

      final r = await DetectDuplicatesUseCase(db: db, logger: logger)(
        importedRows: [row],
        accountId: kAccountId,
        toleranceDays: 1,
      );

      expect(r.duplicates, isEmpty);
      expect(r.holdConfirmations, isEmpty);
    });

    test('детект подарка: отказ чтения строки даёт 0.0', () async {
      final broken = _MockRow();
      when(() => broken.merchantName).thenThrow(Exception('bad row'));

      final c = await DetectGiftCandidateUseCase(logger: logger)(
        row: broken,
        db: db,
      );

      expect(c, 0.0);
    });

    test('режим секретности: отказ настроек даёт пустой список', () async {
      await drop('app_settings');

      final r = await CheckSecrecyModeUseCase(
        db: db,
        giftDetector: DetectGiftCandidateUseCase(logger: logger),
        logger: logger,
      )(transactions: const [], targetSpaceId: null, userId: kUserId);

      expect(r, isEmpty);
    });

    test('детект переводов: отказ чтения счетов даёт пустой список', () async {
      final row = _row();
      await drop('accounts');

      final r = await DetectTransfersUseCase(db: db, logger: logger)(
        importedRows: [row],
        sourceAccountId: kAccountId,
        interbankToleranceDays: 3,
        sbpToleranceMinutes: 5,
      );

      expect(r, isEmpty);
    });

    test('отказ поиска целевого счёта не роняет СБП-сценарий', () async {
      final at = DateTime.utc(2026, 7, 15, 12);
      final expense = _row(amount: -10000, merchant: 'СБП перевод', date: at);
      final income = _row(amount: 10000, merchant: 'СБП', date: at);
      await drop('transactions');

      final r = await DetectTransfersUseCase(db: db, logger: logger)(
        importedRows: [expense, income],
        sourceAccountId: kAccountId,
        interbankToleranceDays: 3,
        sbpToleranceMinutes: 5,
      );

      expect(r.length, 1);
      expect(r.single.targetAccountId, kAccountId);
    });
  }, skip: skip);
}