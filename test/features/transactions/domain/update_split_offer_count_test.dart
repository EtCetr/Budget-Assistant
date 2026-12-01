import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';
import 'package:mocktail/mocktail.dart';
import 'package:budget_assistant/features/transactions/domain/services/split_offer_settings_port.dart';
import 'package:budget_assistant/features/transactions/domain/usecases/update_split_offer_count_usecase.dart';

class _MockSettings extends Mock implements SplitOfferSettingsPort {}

/// Этап 24: счётчик предложений разделения чека (ТЗ 6.3.48.8).
/// UseCase только делегирует порту; порог 3 отказов живёт в настройках.
void main() {
  late _MockSettings settings;
  late UpdateSplitOfferCountUseCase useCase;

  setUp(() {
    settings = _MockSettings();
    useCase = UpdateSplitOfferCountUseCase(
      settings: settings,
      logger: Logger(level: Level.off),
    );
    when(() => settings.updateSplitOfferCount(
          userId: any(named: 'userId'),
          accepted: any(named: 'accepted'),
        )).thenAnswer((_) async {});
  });

  test('согласие пробрасывается в порт', () async {
    await useCase(userId: 'u1', accepted: true);

    verify(() => settings.updateSplitOfferCount(userId: 'u1', accepted: true))
        .called(1);
  });

  test('отказ пробрасывается в порт', () async {
    await useCase(userId: 'u1', accepted: false);

    verify(() => settings.updateSplitOfferCount(userId: 'u1', accepted: false))
        .called(1);
  });

  test('ошибка порта пробрасывается', () async {
    when(() => settings.updateSplitOfferCount(
          userId: any(named: 'userId'),
          accepted: any(named: 'accepted'),
        )).thenThrow(Exception('db down'));

    await expectLater(
      useCase(userId: 'u1', accepted: true),
      throwsA(isA<Exception>()),
    );
  });
}