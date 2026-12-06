import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';
import 'package:mocktail/mocktail.dart';
import 'package:uuid/uuid.dart';
import 'package:budget_assistant/core/errors/result.dart';
import 'package:budget_assistant/features/loyalty_cards/domain/entities/loyalty_card_form_data.dart';
import 'package:budget_assistant/features/loyalty_cards/domain/usecases/build_loyalty_card_draft_usecase.dart';
import 'package:budget_assistant/features/loyalty_cards/domain/usecases/validate_loyalty_card_form_usecase.dart';

class _MockForm extends Mock implements LoyaltyCardFormData {}

/// Этап 24 (D24-150): валидация карты гасит отказ в Error,
/// построение DTO пробрасывает.
void main() {
  late Logger logger;
  late _MockForm form;

  setUp(() {
    logger = Logger(level: Level.off);
    form = _MockForm();
  });

  test('валидация: отказ чтения формы превращается в Error', () {
    when(() => form.storeName).thenThrow(Exception('bad form'));

    final r = ValidateLoyaltyCardFormUseCase(logger: logger)(form: form);

    expect(r, isA<Error<LoyaltyCardFormData>>());
  });

  test('построение DTO: отказ чтения формы пробрасывается', () {
    when(() => form.barcodeData).thenThrow(Exception('bad form'));

    expect(
      () => BuildLoyaltyCardDraftUseCase(
        uuid: const Uuid(),
        logger: logger,
      )(form: form, userId: 'u1'),
      throwsA(isA<Exception>()),
    );
  });
}