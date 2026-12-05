import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Этап 24 (D24-107): подмена path_provider и своего MediaStore-канала.
///
/// Имя канала и методы верифицированы по path_provider_platform_interface
/// 2.1.3: дефолтный instance = MethodChannelPathProvider, который вызывает
/// getTemporaryDirectory / getApplicationDocumentsDirectory на
/// MethodChannel('plugins.flutter.io/path_provider').
/// В flutter_test плагины не регистрируются, поэтому instance остаётся
/// дефолтным и мок канала перехватывает вызовы.
const MethodChannel _pathChannel =
    MethodChannel('plugins.flutter.io/path_provider');
const MethodChannel _mediaChannel = MethodChannel('budget_assistant/clock');

/// Регистрирует мок и возвращает временный каталог для файлов экспорта.
Directory installFakePaths() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final dir = Directory.systemTemp.createTempSync('ba_paths_');
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(_pathChannel, (call) async => dir.path);
  return dir;
}

void removeFakePaths(Directory dir) {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(_pathChannel, null);
  if (dir.existsSync()) {
    dir.deleteSync(recursive: true);
  }
}

/// Мок нативного сохранения в Downloads (D24-109).
/// [result] = null проверяет фолбэк UseCase.
void mockSaveToDownloads({String? result}) {
  TestWidgetsFlutterBinding.ensureInitialized();
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(_mediaChannel, (call) async => result);
}

void removeSaveToDownloads() {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(_mediaChannel, null);
}