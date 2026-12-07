import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';
import 'package:budget_assistant/core/database/app_database.dart';
import 'package:budget_assistant/features/import/domain/entities/column_mapping.dart';
import 'package:budget_assistant/features/import/domain/entities/import_options.dart';
import 'package:budget_assistant/features/import/domain/usecases/auto_categorize_usecase.dart';
import 'package:budget_assistant/features/import/domain/usecases/auto_detect_columns_usecase.dart';
import 'package:budget_assistant/features/import/domain/usecases/detect_duplicates_usecase.dart';
import 'package:budget_assistant/features/import/domain/usecases/finalize_import_usecase.dart';
import 'package:budget_assistant/features/import/domain/usecases/import_transactions_usecase.dart';
import 'package:budget_assistant/features/import/domain/usecases/mark_transfers_usecase.dart';
import 'package:budget_assistant/features/import/domain/usecases/parse_import_file_usecase.dart';
import '../../../helpers/fake_import_repository.dart';
import '../../../helpers/sqlite_probe.dart';
import '../../../helpers/test_db.dart';

/// Этап 24: отказы конвейера импорта.
/// Оркестратор — отказ чтения настроек; финализация — отказ записи строк.
/// Ожидание «нет результата» допускает и null, и проброс: контракт один —
/// импортированные строки не создаются.
void main() {
  final skip = sqliteSkipReason();

  group('Отказы конвейера импорта (in-memory)', () {
    late AppDatabase db;
    late TestSeed seed;
    late Directory tmp;
    late Logger logger;
    late ImportTransactionsUseCase orchestrator;

    const mapping = ColumnMapping(
      dateColumnIndex: 0,
      amountColumnIndex: 1,
      merchantColumnIndex: 2,
    );

    setUp(() async {
      db = openTestDb();
      seed = TestSeed(db);
      await seed.base();
      await db.appSettingsDao.getForUser(kUserId);
      tmp = Directory.systemTemp.createTempSync('ba_import_fail_');
      logger = Logger(level: Level.off);
      orchestrator = ImportTransactionsUseCase(
        parseUseCase: ParseImportFileUseCase(
          autoDetect: AutoDetectColumnsUseCase(logger: logger),
          logger: logger,
        ),
        duplicates: DetectDuplicatesUseCase(db: db, logger: logger),
        markTransfers: MarkTransfersUseCase(),
        categorize: AutoCategorizeUseCase(db: db, logger: logger),
        settingsDao: db.appSettingsDao,
        logger: logger,
      );
    });

    tearDown(() async {
      await db.close();
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    });

    Future<String> writeCsv() async {
      final f = File('${tmp.path}${Platform.pathSeparator}statement.csv');
      await f.writeAsString('01.07.2026;-1500,00;Пятёрочка\n', flush: true);
      return f.path;
    }

    Future<void> drop(String table) async {
      await db.customStatement('PRAGMA foreign_keys = OFF');
      await db.customStatement('DROP TABLE IF EXISTS $table');
    }

    test('оркестратор: отказ чтения настроек не даёт результата', () async {
      final path = await writeCsv();
      await drop('app_settings');

      final result = await orchestrator(
        storedPath: path,
        format: 'csv',
        config: makeParserConfig(id: 'pc_fail'),
        mapping: mapping,
        targetAccountId: kAccountId,
        targetSpaceId: null,
        userId: kUserId,
        options: const ImportOptions(),
      ).catchError((Object _) => null);

      expect(result, isNull);
    });

    test('финализация: отказ записи строк не даёт результата', () async {
      final path = await writeCsv();
      final parsed = await orchestrator(
        storedPath: path,
        format: 'csv',
        config: makeParserConfig(id: 'pc_fail'),
        mapping: mapping,
        targetAccountId: kAccountId,
        targetSpaceId: null,
        userId: kUserId,
        options: const ImportOptions(),
      );
      expect(parsed, isNotNull);

      await drop('transactions');

      final outcome = await FinalizeImportUseCase(db: db, logger: logger)(
        importResult: parsed!,
        userId: kUserId,
        selectedRowIndices: const {0},
      ).catchError((Object _) => null);

      expect(outcome, isNull);
    });
  }, skip: skip);
}