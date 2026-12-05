import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:budget_assistant/core/services/secure_storage_service.dart';
import 'package:budget_assistant/features/security/domain/usecases/export_encryption_keys_usecase.dart';
import '../../../helpers/fake_path_provider.dart';

class _MockStorage extends Mock implements SecureStorageService {}

/// Этап 24: экспорт ключей (ТЗ 6.3.28.17, D21-35).
/// Файл .enc = JSON{version, kdf, salt, data}; data — AES-256-GCM.
/// Открытых значений ключей в файле быть не должно.
void main() {
  late _MockStorage storage;
  late Directory dir;
  late ExportEncryptionKeysUseCase useCase;

  setUp(() {
    dir = installFakePaths();
    storage = _MockStorage();
    when(() => storage.readAll()).thenAnswer(
      (_) async => {'enc_key_s1': 'SUPER-SECRET-VALUE', 'pin_code_hash': 'hash'},
    );
    useCase = ExportEncryptionKeysUseCase(storage: storage);
  });

  tearDown(() => removeFakePaths(dir));

  test('файл .enc содержит версию, kdf, соль и шифрованные данные', () async {
    final path = await useCase('my-password');

    expect(path, endsWith('.enc'));
    final map =
        jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;
    expect(map['version'], 1);
    expect(map['kdf'], 'sha256(password+salt)');
    expect(map['salt'], isA<String>());
    expect((map['salt'] as String), isNotEmpty);
    expect(map['data'], isA<String>());
    expect(map['exported_at'], isA<String>());
  });

  test('открытых значений ключей в файле нет', () async {
    final path = await useCase('my-password');

    final raw = File(path).readAsStringSync();

    expect(raw, isNot(contains('SUPER-SECRET-VALUE')));
    expect(raw, isNot(contains('enc_key_s1')));
  });

  test('каждый экспорт использует новую случайную соль', () async {
    final first = jsonDecode(File(await useCase('p')).readAsStringSync())
        as Map<String, dynamic>;
    final second = jsonDecode(File(await useCase('p')).readAsStringSync())
        as Map<String, dynamic>;

    expect(first['salt'], isNot(second['salt']));
  });

  test('ошибка чтения хранилища пробрасывается', () async {
    when(() => storage.readAll()).thenThrow(Exception('keystore down'));

    await expectLater(useCase('p'), throwsA(isA<Exception>()));
  });
}