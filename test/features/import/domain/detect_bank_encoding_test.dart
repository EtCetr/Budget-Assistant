import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';
import 'package:budget_assistant/features/import/domain/entities/parser_config.dart';
import 'package:budget_assistant/features/import/domain/usecases/detect_bank_from_file_usecase.dart';

/// Этап 24 (D24-131): cp1251-декодер детекта банка.
/// Ё = 168, ё = 184 — отдельные ветки; остальные 128..191 идут passthrough.
/// Конфиг только с keywords: 1 из 1 = 1.0 (прецедент D24-45).
ParserConfig _config(String keyword) => ParserConfig(
      id: 'pc1',
      bankName: 'Т-Банк',
      bankCode: 'tbank',
      supportedFormats: const ['csv'],
      configJson: '{}',
      detectionPatterns: '{"keywords":["$keyword"]}',
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );

void main() {
  late Directory dir;
  late DetectBankFromFileUseCase useCase;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('ba_cp1251_');
    useCase = DetectBankFromFileUseCase(logger: Logger(level: Level.off));
  });

  tearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  Future<String> writeBytes(String name, List<int> bytes) async {
    final f = File('${dir.path}${Platform.pathSeparator}$name');
    await f.writeAsBytes(bytes);
    return f.path;
  }

  test('заглавная Ё (байт 168) декодируется и находится', () async {
    // Ёлка = 168 235 234 224
    final path = await writeBytes('a.csv', [168, 235, 234, 224, 10]);

    final r = await useCase(filePath: path, configs: [_config('Ёлка')]);

    expect(r.length, 1);
    expect(r.single.confidence, 1.0);
  });

  test('строчная ё (байт 184) и passthrough прочих байтов', () async {
    // ёлка = 184 235 234 224, затем байт 150 (не буква) и перевод строки
    final path = await writeBytes('b.csv', [184, 235, 234, 224, 150, 10]);

    final r = await useCase(filePath: path, configs: [_config('ёлка')]);

    expect(r.length, 1);
    expect(r.single.bankCode, 'tbank');
  });
}