import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';
import 'package:budget_assistant/features/savings_goals/domain/usecases/export_savings_analytics_usecase.dart';
import '../../../helpers/fake_path_provider.dart';

/// Этап 24 (D24-127): PNG-снимок RepaintBoundary в widget-тесте.
/// toImage и toByteData — реальные вызовы движка, поэтому runAsync.
void main() {
  late Directory dir;
  late ExportSavingsAnalyticsUseCase useCase;

  setUp(() {
    dir = installFakePaths();
    useCase = ExportSavingsAnalyticsUseCase(logger: Logger(level: Level.off));
  });

  tearDown(() => removeFakePaths(dir));

  testWidgets('снимок графика сохраняется в PNG', (tester) async {
    final key = GlobalKey();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: RepaintBoundary(
          key: key,
          child: const SizedBox(
            width: 120,
            height: 80,
            child: ColoredBox(color: Color(0xFF1E293B)),
          ),
        ),
      ),
    );

    final path = await tester.runAsync(() => useCase.exportPng(key));

    expect(path, isNotNull);
    expect(path, endsWith('.png'));
    expect(File(path!).existsSync(), isTrue);
    expect(File(path).lengthSync(), greaterThan(0));
  });

  testWidgets('виджет без RepaintBoundary отклоняется', (tester) async {
    final key = GlobalKey();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Text('график', key: key),
      ),
    );

    await expectLater(
      useCase.exportPng(key),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('RepaintBoundary'),
        ),
      ),
    );
  });
}