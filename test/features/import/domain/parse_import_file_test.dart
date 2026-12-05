import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';
import 'package:path/path.dart' as p;
import 'package:budget_assistant/features/import/domain/entities/parser_config.dart';
import 'package:budget_assistant/features/import/domain/usecases/auto_detect_columns_usecase.dart';
import 'package:budget_assistant/features/import/domain/usecases/parse_import_file_usecase.dart';
import '../../../helpers/fake_path_provider.dart';

/// Этап 24: загрузка файла импорта (ТЗ 6.3.25).
/// call() копирует файл в documents/imports/{uuid}.{ext}, парсит первым
/// проходом, при уверенности > 0 перепарсивает с найденным маппингом.
///
/// path_provider подменён моком канала (D24-107) — ветка доступна на хосте.
ParserConfig _config(String configJson) => ParserConfig(
      id: 'pc1',
      bankName: 'Т-Банк',
      bankCode: 'tbank',
      supportedFormats: const ['csv', 'xlsx', 'pdf'],
      configJson: configJson,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );

void main() {
  late Directory dir;
  late Directory src;
  late ParseImportFileUseCase useCase;

  setUp(() {
    dir = installFakePaths();
    src = Directory.systemTemp.createTempSync('ba_src_');
    final logger = Logger(level: Level.off);
    useCase = ParseImportFileUseCase(
      autoDetect: AutoDetectColumnsUseCase(logger: logger),
      logger: logger,
    );
  });

  tearDown(() {
    if (src.existsSync()) src.deleteSync(recursive: true);
    removeFakePaths(dir);
  });

  Future<String> writeCsv(
    String name,
    String content,
  ) async {
    final f = File(p.join(src.path, name));
    await f.writeAsString(content);
    return f.path;
  }

  test('файл не найден — not_found', () async {
    final r = await useCase(
      sourcePath: p.join(src.path, 'нет.csv'),
      config: _config('{}'),
    );

    expect(r.isSuccess, isFalse);
    expect(r.errorCode, 'not_found');
    expect(r.file, isNull);
  });

  test('файл больше 50 МБ — too_large', () async {
    final f = File(p.join(src.path, 'big.csv'));
    final raf = await f.open(mode: FileMode.write);
    await raf.setPosition(50 * 1024 * 1024);
    await raf.writeByte(0);
    await raf.close();

    final r = await useCase(sourcePath: f.path, config: _config('{}'));

    expect(r.errorCode, 'too_large');
    expect(r.isSuccess, isFalse);
  });

  test('CSV копируется в documents/imports и парсится', () async {
    final path = await writeCsv(
      'vypiska.csv',
      '01.07.2026;-150.00;Магазин\n',
    );

    final r = await useCase(sourcePath: path, config: _config('{}'));

    expect(r.isSuccess, isTrue);
    final file = r.file!;
    expect(file.fileName, 'vypiska.csv');
    expect(file.format, 'csv');
    expect(file.fileSizeBytes, greaterThan(0));
    expect(file.storedPath, startsWith(p.join(dir.path, 'imports')));
    expect(File(file.storedPath).existsSync(), isTrue);
    expect(file.rawRows, isNotEmpty);
    expect(file.parseResult.rows, isNotEmpty);
  });

  test('неизвестное расширение трактуется как csv', () async {
    final path = await writeCsv(
      'vypiska.txt',
      '01.07.2026;-150.00;Магазин\n',
    );

    final r = await useCase(sourcePath: path, config: _config('{}'));

    expect(r.file!.format, 'csv');
    expect(r.file!.storedPath, endsWith('.csv'));
  });

  test('no_autodetect отключает автоопределение колонок', () async {
    final path = await writeCsv(
      'vypiska.csv',
      '01.07.2026;-150.00;Магазин\n',
    );

    final r = await useCase(
      sourcePath: path,
      config: _config('{"csv":{"no_autodetect":true}}'),
    );

    expect(r.file!.detectionConfidence, 0);
    expect(r.file!.detectedMapping.dateColumnIndex, 0);
    expect(r.file!.detectedMapping.amountColumnIndex, 1);
    expect(r.file!.detectedMapping.merchantColumnIndex, 2);
  });

  test('уверенный автодетект даёт ненулевую confidence', () async {
    final path = await writeCsv(
      'vypiska.csv',
      '01.07.2026;-150.00;Магазин\n02.07.2026;-200.00;Аптека\n',
    );

    final r = await useCase(sourcePath: path, config: _config('{}'));

    expect(r.file!.detectionConfidence, greaterThan(0));
    expect(r.file!.parseResult.rows.length, 2);
  });

  test('битый configJson не роняет загрузку — дефолтный маппинг', () async {
    final path = await writeCsv(
      'vypiska.csv',
      '01.07.2026;-150.00;Магазин\n',
    );

    final r = await useCase(
      sourcePath: path,
      config: _config('{не json'),
    );

    expect(r.isSuccess, isTrue);
    expect(r.file!.detectedMapping.csvSeparator, ';');
    expect(r.file!.detectedMapping.dateFormat, 'dd.MM.yyyy');
  });

  test('секция конфига задаёт индексы, разделитель и пропуск строк',
      () async {
    final path = await writeCsv(
      'vypiska.csv',
      'заголовок,ещё,дата\n-150.00,Магазин,01.07.2026\n',
    );

    final r = await useCase(
      sourcePath: path,
      config: _config(
        '{"csv":{"no_autodetect":true,"separator":",","skip_rows":1,'
        '"date_column":2,"amount_column":0,"merchant_column":1}}',
      ),
    );

    final m = r.file!.detectedMapping;
    expect(m.csvSeparator, ',');
    expect(m.skipRows, 1);
    expect(m.dateColumnIndex, 2);
    expect(m.amountColumnIndex, 0);
    expect(m.merchantColumnIndex, 1);
    expect(r.file!.parseResult.rows, isNotEmpty);
  });

  test('каталог imports занят файлом — parse_error', () async {
    final path = await writeCsv(
      'vypiska.csv',
      '01.07.2026;-150.00;Магазин\n',
    );
    File(p.join(dir.path, 'imports')).createSync();

    final r = await useCase(sourcePath: path, config: _config('{}'));

    expect(r.errorCode, 'parse_error');
    expect(r.isSuccess, isFalse);
  });

  test('reparse с финальным маппингом перечитывает копию', () async {
    final path = await writeCsv(
      'vypiska.csv',
      '01.07.2026;-150.00;Магазин\n',
    );
    final loaded = await useCase(sourcePath: path, config: _config('{}'));
    final file = loaded.file!;

    final again = await useCase.reparse(
      storedPath: file.storedPath,
      format: 'csv',
      configJson: '{}',
      mapping: file.detectedMapping,
    );

    expect(again.rows, isNotEmpty);
    expect(again.error, isNull);
  });

  test('reparse отсутствующего файла возвращает ошибку, не бросает',
      () async {
    final again = await useCase.reparse(
      storedPath: p.join(src.path, 'нет.csv'),
      format: 'csv',
      configJson: '{}',
      mapping: (await useCase(
        sourcePath: await writeCsv('x.csv', '01.07.2026;-1.00;А\n'),
        config: _config('{}'),
      ))
          .file!
          .detectedMapping,
    );

    expect(again.rows, isEmpty);
    expect(again.totalRows, 0);
    expect(again.error, isNotNull);
  });
}