import 'package:flutter/material.dart'
    show Directionality, GlobalKey, Text, TextDirection;
import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';
import 'package:mocktail/mocktail.dart';
import 'package:budget_assistant/core/services/secure_flag_service.dart';
import 'package:budget_assistant/features/admin/domain/repositories/admin_repository.dart';
import 'package:budget_assistant/features/year_in_review/domain/usecases/share_year_in_review_slide_usecase.dart';

class _MockSecureFlag extends Mock implements SecureFlagService {}

class _MockAdminRepo extends Mock implements AdminRepository {}

/// Этап 24: до-плагиновые проверки шеринга слайда (ТЗ 6.3.37.10).
/// Ошибки «слайд не отрисован» и «нет RepaintBoundary» бросаются до
/// обращения к FLAG_SECURE / Share Sheet / временным файлам.
///
/// mocktail: any() на параметре типа Duration требует fallback-значения.
void main() {
  setUpAll(() {
    registerFallbackValue(Duration.zero);
  });

  late _MockSecureFlag secureFlag;
  late _MockAdminRepo adminRepo;
  late ShareYearInReviewSlideUseCase useCase;

  setUp(() {
    secureFlag = _MockSecureFlag();
    adminRepo = _MockAdminRepo();
    useCase = ShareYearInReviewSlideUseCase(
      logger: Logger(level: Level.off),
      secureFlag: secureFlag,
      adminRepository: adminRepo,
    );
  });

  test('слайд ещё не отрисован — StateError, плагины не тронуты', () async {
    final key = GlobalKey();

    await expectLater(
      useCase(
        year: 2026,
        slideIndex: 0,
        spaceId: null,
        actorId: 'u1',
        boundaryKey: key,
        screenCaptureProtection: true,
      ),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('не отрисован'),
        ),
      ),
    );

    verifyNever(() => secureFlag.disableTemporarily(any()));
    verifyNever(() => secureFlag.restore());
  });

  testWidgets('виджет без RepaintBoundary — StateError', (tester) async {
    final key = GlobalKey();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Text('слайд', key: key),
      ),
    );

    await expectLater(
      useCase(
        year: 2026,
        slideIndex: 3,
        spaceId: null,
        actorId: 'u1',
        boundaryKey: key,
        screenCaptureProtection: false,
      ),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('RepaintBoundary'),
        ),
      ),
    );

    verifyNever(() => secureFlag.disableTemporarily(any()));
  });
}