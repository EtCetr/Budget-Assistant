import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';
import 'package:budget_assistant/features/savings_goals/domain/usecases/export_savings_analytics_usecase.dart';
import '../../../helpers/fake_path_provider.dart';

/// Этап 24: отказы записи файла и чтения перед сохранением в Downloads.
void main() {
  late Directory dir;
  late ExportSavingsAnalyticsUseCase useCase;

  setUp(() {
    dir = installFakePaths();
    useCase = ExportSavingsAnalyticsUseCase(logger: Logger(level: Level.off));
  });

  tearDown(() => removeFakePaths(dir));

  test('недоступный каталог — отказ записи XLSX пробрасывается', () async {
    dir.deleteSync(recursive: true);

    await expectLater(
      useCase.exportXlsx(goals: const [], transactions: const []),
      throwsA(isA<FileSystemException>()),
    );
  });

  test('несуществующий файл — отказ чтения перед сохранением', () async {
    await expectLater(
      useCase.saveToDownloads(
        '${dir.path}${Platform.pathSeparator}нет.csv',
        'text/csv',
      ),
      throwsA(isA<FileSystemException>()),
    );
  });
}