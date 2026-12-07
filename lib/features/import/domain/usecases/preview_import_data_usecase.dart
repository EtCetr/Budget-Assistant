import 'dart:math' as math;
import '../entities/preview_table_data.dart';

/// Матрица предпросмотра: первые N строк + буквенные заголовки колонок
/// (ТЗ 6.3.25.12).
///
/// Этап 24.9 (D24-164): буквы собирались в обратном порядке — индекс 27
/// давал «BA» вместо «AB». Теперь старший разряд пишется первым.
class PreviewImportDataUseCase {
  PreviewTableData call(List<List<String>> rawRows, {int limit = 10}) {
    try {
      final rows = rawRows.take(limit).toList();
      if (rows.isEmpty) return const PreviewTableData(columnLabels: [], rows: []);
      final colCount = rows.map((r) => r.length).reduce(math.max);
      final labels = List.generate(colCount, _columnLabel);
      return PreviewTableData(columnLabels: labels, rows: rows);
    } catch (_) {
      return const PreviewTableData(columnLabels: [], rows: []);
    }
  }

  String _columnLabel(int i) {
    final chars = <String>[];
    var idx = i;
    while (idx >= 0) {
      chars.insert(0, String.fromCharCode(65 + (idx % 26)));
      idx = (idx ~/ 26) - 1;
    }
    return chars.join();
  }
}