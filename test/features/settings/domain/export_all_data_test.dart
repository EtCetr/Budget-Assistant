import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:budget_assistant/core/database/app_database.dart';
import 'package:budget_assistant/features/settings/domain/usecases/export_all_data_usecase.dart';
import '../../../helpers/fake_path_provider.dart';
import '../../../helpers/sqlite_probe.dart';
import '../../../helpers/test_db.dart';

/// Этап 24: XLSX-экспорт всех данных (ТЗ 6.9 / 6.3.38.9).
/// 3 листа: Транзакции / Счета / Цели. Ручной OOXML через archive.
/// path_provider подменён моком канала (D24-107).
void main() {
  final skip = sqliteSkipReason();

  group('ExportAllDataUseCase (in-memory + мок path_provider)', () {
    late AppDatabase db;
    late TestSeed seed;
    late Directory dir;
    late ExportAllDataUseCase useCase;

    setUp(() async {
      dir = installFakePaths();
      db = openTestDb();
      seed = TestSeed(db);
      await seed.base();
      useCase = ExportAllDataUseCase(db: db);
    });

    tearDown(() async {
      await db.close();
      removeFakePaths(dir);
    });

    test('файл .xlsx создаётся во временном каталоге', () async {
      await seed.tx(id: 't1', amountKopecks: 12345, categoryId: 'c1');

      final path = await useCase();

      expect(path, endsWith('.xlsx'));
      expect(path, startsWith(dir.path));
      expect(File(path).existsSync(), isTrue);
      expect(File(path).lengthSync(), greaterThan(0));
    });

    test('архив содержит три листа данных', () async {
      final path = await useCase();

      final archive = ZipDecoder().decodeBytes(File(path).readAsBytesSync());
      final names = archive.files.map((f) => f.name).toSet();

      expect(names, contains('xl/worksheets/sheet1.xml'));
      expect(names, contains('xl/worksheets/sheet2.xml'));
      expect(names, contains('xl/worksheets/sheet3.xml'));
    });

    test('служебные части OOXML на месте', () async {
      final path = await useCase();

      final archive = ZipDecoder().decodeBytes(File(path).readAsBytesSync());
      final names = archive.files.map((f) => f.name).toSet();

      expect(names, contains('[Content_Types].xml'));
      expect(names, contains('_rels/.rels'));
      expect(names, contains('xl/workbook.xml'));
      expect(names, contains('xl/_rels/workbook.xml.rels'));
    });

    test('недоступный каталог — ошибка пробрасывается', () async {
      dir.deleteSync(recursive: true);

      await expectLater(useCase(), throwsA(isA<FileSystemException>()));
    });
  }, skip: skip);
}