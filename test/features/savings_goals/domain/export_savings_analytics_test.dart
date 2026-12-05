import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/widgets.dart' show GlobalKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';
import 'package:budget_assistant/core/enums/transaction_enums.dart';
import 'package:budget_assistant/features/savings_goals/domain/entities/savings_goal.dart';
import 'package:budget_assistant/features/savings_goals/domain/usecases/export_savings_analytics_usecase.dart';
import 'package:budget_assistant/features/transactions/domain/models/transaction.dart';
import '../../../helpers/fake_path_provider.dart';
import '../../../helpers/fake_savings_goals_repository.dart';

/// Этап 24: экспорт аналитики целей (ТЗ 6.3.18.13).
/// XLSX — 2 листа, CSV — UTF-8 с BOM. Кириллица обязана выживать:
/// до фикса байты писались через codeUnits и русские имена ломались.
Transaction _tx({int amount = 50000, bool withdrawal = false}) => Transaction(
      id: 't1',
      accountId: 'a1',
      userId: 'u1',
      date: DateTime.utc(2026, 7, 15, 12),
      amount: amount,
      type: withdrawal ? TransactionType.income : TransactionType.expense,
      isWithdrawal: withdrawal,
      createdAt: DateTime.utc(2026, 7, 15),
      updatedAt: DateTime.utc(2026, 7, 15),
    );

void main() {
  late Directory dir;
  late ExportSavingsAnalyticsUseCase useCase;

  setUp(() {
    dir = installFakePaths();
    useCase = ExportSavingsAnalyticsUseCase(logger: Logger(level: Level.off));
  });

  tearDown(() {
    removeSaveToDownloads();
    removeFakePaths(dir);
  });

  group('XLSX', () {
    test('файл создаётся и содержит два листа', () async {
      final path = await useCase.exportXlsx(
        goals: [makeGoal(id: 'g1')],
        transactions: [_tx()],
      );

      expect(path, endsWith('.xlsx'));
      expect(File(path).existsSync(), isTrue);
      final names = ZipDecoder()
          .decodeBytes(File(path).readAsBytesSync())
          .files
          .map((f) => f.name)
          .toSet();
      expect(names, contains('xl/worksheets/sheet1.xml'));
      expect(names, contains('xl/worksheets/sheet2.xml'));
    });

    test('служебные части OOXML на месте', () async {
      final path = await useCase.exportXlsx(goals: const [], transactions: const []);

      final names = ZipDecoder()
          .decodeBytes(File(path).readAsBytesSync())
          .files
          .map((f) => f.name)
          .toSet();
      expect(names, contains('[Content_Types].xml'));
      expect(names, contains('xl/workbook.xml'));
      expect(names, contains('xl/_rels/workbook.xml.rels'));
    });

    test('пустые списки не роняют экспорт', () async {
      final path = await useCase.exportXlsx(goals: const [], transactions: const []);

      expect(File(path).lengthSync(), greaterThan(0));
    });
  });

  group('CSV', () {
    test('начинается с BOM и содержит заголовок', () async {
      final path = await useCase.exportCsv(goals: [makeGoal(id: 'g1')]);

      final bytes = File(path).readAsBytesSync();
      expect(bytes.sublist(0, 3), [0xEF, 0xBB, 0xBF]);
      expect(utf8.decode(bytes.sublist(3)), contains('Название,Целевая,Накоплено'));
    });

    test('кириллица названия цели сохраняется (регресс codeUnits)', () async {
      final path = await useCase.exportCsv(
        goals: [makeGoal(id: 'g1', name: 'Отпуск на море')],
      );

      final text = utf8.decode(File(path).readAsBytesSync().sublist(3));
      expect(text, contains('Отпуск на море'));
    });

    test('кавычки в названии удваиваются', () async {
      final path = await useCase.exportCsv(
        goals: [makeGoal(id: 'g1', name: 'Цель "мечта"')],
      );

      final text = utf8.decode(File(path).readAsBytesSync().sublist(3));
      expect(text, contains('""мечта""'));
    });

    test('суммы, процент и статус пишутся в строку', () async {
      final path = await useCase.exportCsv(
        goals: [makeGoal(id: 'g1', target: 10000000, current: 5000000)],
      );

      final text = utf8.decode(File(path).readAsBytesSync().sublist(3));
      expect(text, contains('10000000'));
      expect(text, contains('5000000'));
      expect(text, contains('50'));
      expect(text, contains(SavingsGoalStatus.active));
    });
  });

  group('PNG guards', () {
    test('график не отрисован — StateError', () async {
      await expectLater(
        useCase.exportPng(GlobalKey()),
        throwsA(isA<StateError>()),
      );
    });
  });

  group('Сохранение и ошибки', () {
    test('saveToDownloads возвращает uri нативного слоя', () async {
      mockSaveToDownloads(result: 'content://downloads/7');
      final path = await useCase.exportCsv(goals: [makeGoal(id: 'g1')]);

      expect(await useCase.saveToDownloads(path, 'text/csv'), 'content://downloads/7');
    });

    test('null-ответ даёт понятный фолбэк', () async {
      mockSaveToDownloads(result: null);
      final path = await useCase.exportCsv(goals: [makeGoal(id: 'g1')]);

      final saved = await useCase.saveToDownloads(path, 'text/csv');
      expect(saved, startsWith('Downloads/BudgetAssistant/'));
      expect(saved, endsWith('.csv'));
    });

    test('недоступный каталог — ошибка пробрасывается', () async {
      dir.deleteSync(recursive: true);

      await expectLater(
        useCase.exportCsv(goals: [makeGoal(id: 'g1')]),
        throwsA(isA<FileSystemException>()),
      );
    });
  });
}