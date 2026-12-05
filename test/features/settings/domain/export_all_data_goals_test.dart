import 'dart:io';

import 'package:archive/archive.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:budget_assistant/core/database/app_database.dart';
import 'package:budget_assistant/features/settings/domain/usecases/export_all_data_usecase.dart';
import '../../../helpers/fake_path_provider.dart';
import '../../../helpers/sqlite_probe.dart';
import '../../../helpers/test_db.dart';

/// Этап 24: лист «Цели» в экспорте всех данных (ТЗ 6.9).
/// Процент считается только при target > 0 — деления на ноль нет.
void main() {
  final skip = sqliteSkipReason();

  group('ExportAllDataUseCase: лист целей', () {
    late AppDatabase db;
    late TestSeed seed;
    late Directory dir;

    setUp(() async {
      dir = installFakePaths();
      db = openTestDb();
      seed = TestSeed(db);
      await seed.base();
    });

    tearDown(() async {
      await db.close();
      removeFakePaths(dir);
    });

    Future<void> goal({
      required String id,
      required int target,
      required int current,
      DateTime? deadline,
    }) =>
        db.into(db.savingsGoals).insert(SavingsGoalsCompanion(
              id: Value(id),
              userId: const Value(kUserId),
              name: Value('Цель $id'),
              targetAmount: Value(target),
              currentAmount: Value(current),
              status: const Value('active'),
              isArchived: const Value(false),
              deadline: Value(deadline),
              createdAt: Value(DateTime.utc(2026, 1, 1)),
              updatedAt: Value(DateTime.utc(2026, 7, 1)),
            ));

    test('цели с прогрессом и дедлайном попадают в третий лист', () async {
      await goal(
        id: 'g1',
        target: 10000000,
        current: 5000000,
        deadline: DateTime.utc(2026, 12, 31),
      );
      await goal(id: 'g2', target: 2000000, current: 0);

      final path = await ExportAllDataUseCase(db: db)();

      expect(File(path).existsSync(), isTrue);
      final names = ZipDecoder()
          .decodeBytes(File(path).readAsBytesSync())
          .files
          .map((f) => f.name)
          .toSet();
      expect(names, contains('xl/worksheets/sheet3.xml'));
      expect(File(path).lengthSync(), greaterThan(0));
    });

    test('нулевая целевая сумма не роняет экспорт', () async {
      await goal(id: 'g0', target: 0, current: 0);

      final path = await ExportAllDataUseCase(db: db)();

      expect(File(path).existsSync(), isTrue);
      expect(File(path).lengthSync(), greaterThan(0));
    });
  }, skip: skip);
}