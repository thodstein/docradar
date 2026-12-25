import 'package:docradar/app/theme.dart';
import 'package:docradar/features/remote_access/presentation/web_login_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('WebLoginScreen renders cleanly at desktop and mobile widths', (
    tester,
  ) async {
    final pinCtrl = TextEditingController(text: '123456');
    final pwCtrl = TextEditingController(text: 'secret');
    addTearDown(() {
      pinCtrl.dispose();
      pwCtrl.dispose();
    });
    var submitted = false;
    var idle = 10;

    for (final size in const [Size(1280, 860), Size(390, 844)]) {
      await tester.binding.setSurfaceSize(size);
      await tester.pumpWidget(
        MaterialApp(
          theme: DocRadarTheme.dark(),
          home: WebLoginScreen(
            pinController: pinCtrl,
            passwordController: pwCtrl,
            idleMinutesChoice: idle,
            allowedIdleChoices: const [3, 5, 10, 30],
            onIdleChanged: (v) => idle = v,
            busy: false,
            serverHealth: WebServerHealthStatus.online,
            serverVersion: '1.4.7',
            onSubmit: () => submitted = true,
            isDark: true,
            onToggleTheme: () {},
          ),
        ),
      );
      await tester.pump();
      expect(find.text('DocRadar Web'), findsOneWidget);
      expect(find.textContaining('Домашний ПК в сети'), findsOneWidget);
      expect(find.text('Argon2id + AES-256-GCM в RAM'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }

    await tester.ensureVisible(find.byKey(const Key('web-login-submit')));
    await tester.tap(find.byKey(const Key('web-login-submit')));
    await tester.pump();
    expect(submitted, isTrue);
    await tester.binding.setSurfaceSize(null);
  });
}
