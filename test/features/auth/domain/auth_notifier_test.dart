import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:budget_assistant/core/errors/failures.dart';
import 'package:budget_assistant/core/providers/auth_providers.dart';
import 'package:budget_assistant/core/utils/result.dart';
import 'package:budget_assistant/features/auth/domain/notifiers/auth_notifier.dart';
import 'package:budget_assistant/features/auth/domain/repositories/i_auth_repository.dart';

class _MockAuthRepository extends Mock implements IAuthRepository {}

class _MockAuthResponse extends Mock implements AuthResponse {}

class _MockAuthState extends Mock implements AuthState {}

class _MockSession extends Mock implements Session {}

/// Этап 24: AuthNotifier — состояние входа и делегирование репозиторию.
///
/// Имя провайдера из auth_notifier.g.dart: authProvider
/// (riverpod_generator 4.x отбрасывает суффикс Notifier, D24-62).
/// Провайдер autoDispose — держим подписку через container.listen.
bool _isOk<T>(Result<T> r) =>
    r.when(success: (_) => true, failure: (_) => false);

void main() {
  late _MockAuthRepository repo;
  late _MockAuthResponse response;
  late StreamController<AuthState> events;
  late ProviderContainer container;

  setUp(() {
    repo = _MockAuthRepository();
    response = _MockAuthResponse();
    events = StreamController<AuthState>.broadcast();
    when(() => repo.authStateChanges).thenAnswer((_) => events.stream);
    when(() => repo.signInWithEmailAndPassword(any(), any()))
        .thenAnswer((_) async => Result.success(response));
    when(() => repo.signUpWithEmailAndPassword(any(), any()))
        .thenAnswer((_) async => Result.success(response));
    when(() => repo.signInWithOtp(any()))
        .thenAnswer((_) async => Result.success(null));
    when(() => repo.signInWithGoogle())
        .thenAnswer((_) async => Result.success(true));
    when(() => repo.signOut())
        .thenAnswer((_) async => Result.success(null));

    container = ProviderContainer(
      overrides: [authRepositoryProvider.overrideWithValue(repo)],
    );
    addTearDown(() {
      container.dispose();
      events.close();
    });
  });

  AuthNotifier notifier() {
    container.listen<AuthStatus>(authProvider, (_, __) {});
    return container.read(authProvider.notifier);
  }

  test('начальное состояние — unknown', () {
    notifier();

    expect(container.read(authProvider), AuthStatus.unknown);
  });

  test('вход по email делегирует репозиторию', () async {
    final r = await notifier().signInWithEmailAndPassword('a@b.c', 'pass');

    expect(_isOk(r), isTrue);
    verify(() => repo.signInWithEmailAndPassword('a@b.c', 'pass')).called(1);
  });

  test('регистрация делегирует репозиторию', () async {
    final r = await notifier().signUpWithEmailAndPassword('a@b.c', 'pass');

    expect(_isOk(r), isTrue);
    verify(() => repo.signUpWithEmailAndPassword('a@b.c', 'pass')).called(1);
  });

  test('magic link делегирует репозиторию', () async {
    final r = await notifier().signInWithOtp('a@b.c');

    expect(_isOk(r), isTrue);
    verify(() => repo.signInWithOtp('a@b.c')).called(1);
  });

  test('Google: успех превращается в Result<void>', () async {
    final r = await notifier().signInWithGoogle();

    expect(_isOk(r), isTrue);
  });

  test('Google: отказ репозитория пробрасывается как Failure', () async {
    when(() => repo.signInWithGoogle()).thenAnswer(
      (_) async => Result.failure(const Failure.validation('no browser')),
    );

    expect(_isOk(await notifier().signInWithGoogle()), isFalse);
  });

  test('выход делегирует репозиторию', () async {
    expect(_isOk(await notifier().signOut()), isTrue);
    verify(() => repo.signOut()).called(1);
  });

  test('событие с сессией переводит в authenticated', () async {
    notifier();
    final state = _MockAuthState();
    when(() => state.session).thenReturn(_MockSession());

    events.add(state);
    await Future<void>.delayed(Duration.zero);

    expect(container.read(authProvider), AuthStatus.authenticated);
  });

  test('событие без сессии переводит в unauthenticated', () async {
    notifier();
    final state = _MockAuthState();
    when(() => state.session).thenReturn(null);

    events.add(state);
    await Future<void>.delayed(Duration.zero);

    expect(container.read(authProvider), AuthStatus.unauthenticated);
  });
}