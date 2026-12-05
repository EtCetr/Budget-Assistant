import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:budget_assistant/features/admin/domain/entities/admin_entities.dart';
import 'package:budget_assistant/features/admin/domain/usecases/space_settings_usecases.dart';
import '../../../helpers/fake_admin_repository.dart';
import '../../../helpers/fake_path_provider.dart';

/// Этап 24: XLSX-экспорт пространства (ТЗ 6.3.36.7).
/// 5 листов + аудит space_data_exported с хэшем пути файла.
void main() {
  late FakeAdminRepository repo;
  late Directory dir;
  late ExportSpaceDataUseCase useCase;

  setUp(() {
    dir = installFakePaths();
    repo = FakeAdminRepository();
    repo.exportBundle = SpaceExportBundle(
      members: [
        ExportMemberRow(
          name: 'Иван',
          role: 'admin',
          status: 'active',
          joinedAt: DateTime.utc(2026, 7, 1),
        ),
      ],
      accounts: const [
        ExportAccountRow(
          bank: 'Банк',
          type: 'debit_card',
          balanceKopecks: 100000,
          currency: 'RUB',
        ),
      ],
      transactions: [
        ExportTxRow(
          date: DateTime.utc(2026, 7, 15),
          type: 'expense',
          amountKopecks: 5000,
          merchant: 'Магазин',
          comment: null,
        ),
      ],
      goals: const [
        ExportGoalRow(
          name: 'Отпуск',
          targetKopecks: 10000000,
          currentKopecks: 500000,
          status: 'active',
        ),
      ],
      debts: const [
        ExportDebtRow(
          creditor: 'Иван',
          debtor: 'Пётр',
          amountKopecks: 20000,
          status: 'active',
        ),
      ],
    );
    useCase = ExportSpaceDataUseCase(repo);
  });

  tearDown(() => removeFakePaths(dir));

  Future<String> run({String name = 'Моя семья'}) =>
      useCase(spaceId: 's1', actorId: 'u1', spaceName: name);

  test('файл создаётся, небезопасные символы имени заменяются', () async {
    final path = await run(name: 'Моя семья / 2026');

    expect(path, endsWith('.xlsx'));
    expect(path, contains('space_export_'));
    expect(path, isNot(contains('/2026')));
    expect(File(path).existsSync(), isTrue);
  });

  test('архив содержит пять листов', () async {
    final path = await run();

    final archive = ZipDecoder().decodeBytes(File(path).readAsBytesSync());
    final names = archive.files.map((f) => f.name).toSet();

    for (var i = 1; i <= 5; i++) {
      expect(names, contains('xl/worksheets/sheet$i.xml'));
    }
  });

  test('после экспорта пишется аудит с хэшем пути', () async {
    await run();

    expect(repo.auditLogs.single.action, AuditAction.spaceDataExported);
    expect(repo.auditLogs.single.targetId, 's1');
  });

  test('пустой bundle не роняет экспорт', () async {
    repo.exportBundle = const SpaceExportBundle(
      members: [],
      accounts: [],
      transactions: [],
      goals: [],
      debts: [],
    );

    final path = await run();

    expect(File(path).existsSync(), isTrue);
  });

  test('ошибка репозитория пробрасывается без записи аудита', () async {
    repo.error = Exception('db down');

    await expectLater(run(), throwsA(isA<Exception>()));
    expect(repo.auditLogs, isEmpty);
  });
}