import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';
import 'package:budget_assistant/features/import/domain/entities/column_mapping.dart';
import 'package:budget_assistant/features/import/domain/usecases/auto_detect_columns_usecase.dart';

/// Этап 24 (D24-134): файл только из заголовков — все строки без дат,
/// данных не остаётся, автодетект возвращает базовый маппинг со skipRows.
void main() {
  test('все строки без дат — skipRows по числу строк, confidence 0', () {
    final useCase = AutoDetectColumnsUseCase(logger: Logger(level: Level.off));
    const base = ColumnMapping(
      dateColumnIndex: 0,
      amountColumnIndex: 1,
      merchantColumnIndex: 2,
    );

    final r = useCase(
      rawRows: const [
        ['Шапка', 'Колонка', 'Текст'],
        ['Подзаголовок', 'Ещё', 'Слова'],
        ['Итого', 'Значение', 'Описание'],
      ],
      base: base,
    );

    expect(r.confidence, 0);
    expect(r.mapping.skipRows, 3);
    expect(r.mapping.dateColumnIndex, 0);
    expect(r.mapping.amountColumnIndex, 1);
  });
}