import 'dart:io';

import 'package:docradar/app/app_controller.dart';
import 'package:docradar/core/crypto/crypto_service.dart';
import 'package:docradar/core/crypto/vault_manager.dart';
import 'package:flutter_test/flutter_test.dart';

/// In-memory keystore so widget tests never touch the platform keychain.
class MemoryKeyStore implements SecureKeyStore {
  final Map<String, String> _data = {};

  @override
  Future<void> write(String key, String value) async => _data[key] = value;

  @override
  Future<String?> read(String key) async => _data[key];

  @override
  Future<void> delete(String key) async => _data.remove(key);
}

AppController newTestController(Directory root) => AppController(
      rootDirOverride: root,
      secureStore: MemoryKeyStore(),
      kdfParams: KdfParams.fast,
      useLocalAuth: false,
    );

/// Lets real asynchronous work (file IO, isolates, KDF, Drift background
/// isolate) complete while the widget tester runs in its fake-async zone, then
/// rebuilds the UI.
Future<void> settle(WidgetTester tester, AppController controller) async {
  await tester.pump();
  final sw = Stopwatch()..start();
  while (controller.busy && sw.elapsed < const Duration(seconds: 30)) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 20));
  }
  for (var i = 0; i < 4; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 20));
  }
}

/// Pumps frames with real-time gaps until [condition] holds (or the attempt
/// budget is exhausted), so that real async work (vault init, file IO) can
/// complete without relying on [WidgetTester.pumpAndSettle], which never lets
/// real async progress and therefore spins forever on loading indicators.
Future<void> waitUntil(WidgetTester tester, bool Function() condition, {int maxRounds = 200}) async {
  for (var i = 0; i < maxRounds && !condition(); i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
    await tester.pump(const Duration(milliseconds: 25));
  }
}

/// Pumps a fixed number of frames with real-time gaps so that screens with
/// async work (navigation, settings loading) can finish without
/// [WidgetTester.pumpAndSettle] waiting on an animated progress indicator.
Future<void> idle(WidgetTester tester, {int rounds = 16}) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
    await tester.pump(const Duration(milliseconds: 25));
  }
}
