import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';
import 'package:mocktail/mocktail.dart';
import 'package:budget_assistant/features/import/domain/entities/column_mapping.dart';
import 'package:budget_assistant/features/import/domain/entities/parser_config.dart';
import 'package:budget_assistant/features/import/domain/usecases/auto_detect_columns_usecase.dart';
import 'package:budget_assistant/features/import/domain/usecases/detect_bank_from_file_usecase.dart';

class _MockRows extends Mock implements List<List<String>> {}

class _MockConfig extends Mock implements ParserConfig {}

/// Этап 24 (D24-160): отказ коллекции инъектируется моком списка,
/// отказ конфига — моком Freezed-сущности на первом читаемом геттере.
void main() {
  const base = ColumnMapping(
    dateColumnIndex: 0,
    amountColumnIndex: 1,
    merchantColumnIndex: 2,
  );

  test('автодетект колонок: отказ чтения строк даёт базовый маппинг', () {
    final rows = _MockRows();
    when(() => rows.isEmpty).thenReturn(false);
    when(() => rows.take(any())).thenThrow(Exception('bad rows'));

    final r = AutoDetectColumnsUseCase(logger: Logger(level: Level.off))(
      rawRows: rows,
      base: base,
    );

    expect(r.confidence, 0);
    expect(r.mapping, base);
  });

  test('детект банка: отказ чтения конфига даёт пустой список', () async {
    final dir = Directory.systemTemp.createTempSync('ba_bank_err_');
    addTearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    final file = File('${dir.path}${Platform.pathSeparator}a.csv');
    await file.writeAsString('01.07.2026;-150.00;Магазин\n');

    final config = _MockConfig();
    when(() => config.detectionPatterns).thenThrow(Exception('bad config'));

    final r = await DetectBankFromFileUseCase(logger: Logger(level: Level.off))(
      filePath: file.path,
      configs: [config],
    );

    expect(r, isEmpty);
  });
}