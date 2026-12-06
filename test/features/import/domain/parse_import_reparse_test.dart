import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';
import 'package:budget_assistant/features/import/domain/entities/column_mapping.dart';
import 'package:budget_assistant/features/import/domain/usecases/auto_detect_columns_usecase.dart';
import 'package:budget_assistant/features/import/domain/usecases/parse_import_file_usecase.dart';

/// Этап 24 (D24-140): выбор парсера по формату и отказ повторного парсинга.
/// reparse не трогает path_provider — проверяется на временных файлах.
void main() {
  late Directory dir;
  late ParseImportFileUseCase useCase;

  const mapping = ColumnMapping(
    dateColumnIndex: 0,
    amountColumnIndex: 1,
    merchantColumnIndex: 2,
  );

  setUp(() {
    dir = Directory.systemTemp.createTempSync('ba_reparse_');
    final logger = Logger(level: Level.off);
    useCase = ParseImportFileUseCase(
      autoDetect: AutoDetectColumnsUseCase(logger: logger),
      logger: logger,
    );
  });

  tearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  Future<String> write(String name, List<int> bytes) async {
    final f = File('${dir.path}${Platform.pathSeparator}$name');
    await f.writeAsBytes(bytes);
    return f.path;
  }

  test('xlsx не является zip — ошибка, а не исключение', () async {
    final path = await write('broken.xlsx', [1, 2, 3, 4, 5]);

    final r = await useCase.reparse(
      storedPath: path,
      format: 'xlsx',
      configJson: '{}',
      mapping: mapping,
    );

    expect(r.rows, isEmpty);
    expect(r.error, isNotNull);
  });

  test('pdf на хосте недоступен — ошибка повторного парсинга', () async {
    final path = await write('scan.pdf', [37, 80, 68, 70]);

    final r = await useCase.reparse(
      storedPath: path,
      format: 'pdf',
      configJson: '{}',
      mapping: mapping,
    );

    expect(r.rows, isEmpty);
    expect(r.totalRows, 0);
    expect(r.error, isNotNull);
  });
}