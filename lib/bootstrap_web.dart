import 'package:flutter/material.dart';

import 'web/web_app.dart';

/// Flutter Web bootstrap (W2): Zero-Knowledge browser client. Native
/// `dart:io`/SQLCipher code is excluded through the conditional import in
/// `main.dart`; all state lives in browser RAM.
Future<void> runBootstrap(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const DocRadarWebApp());
}
