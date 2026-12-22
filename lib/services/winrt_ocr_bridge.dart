import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

/// Names of language tags tried on Windows.Media.Ocr. `ru-RU` gives the best
/// Russian model; user-profile languages are used as a fallback by the script.
const String windowsOcrLanguage = 'ru-RU';

/// Calls the offline `Windows.Media.Ocr` (WinRT) API through Windows
/// PowerShell. The script is passed with `-EncodedCommand` (no temp script
/// files) and the image path travels in an environment variable, so no
/// decrypted content is ever written outside the vault temp directory.
class WindowsOcrBridge {
  WindowsOcrBridge({
    Future<ProcessResult> Function(
      String executable,
      List<String> arguments,
      Map<String, String> environment,
    )?
    runProcess,
    Duration timeout = const Duration(seconds: 60),
  }) : _runProcess = runProcess,
       _timeout = timeout;

  final Future<ProcessResult> Function(
    String executable,
    List<String> arguments,
    Map<String, String> environment,
  )?
  _runProcess;
  final Duration _timeout;

  bool get isSupported => !kIsWeb && Platform.isWindows;

  /// Runs the process with a hard timeout; on timeout the child is killed so
  /// a hung PowerShell can never write OCR text after cleanup.
  Future<ProcessResult> _runManaged(
    String executable,
    List<String> arguments,
    Map<String, String> environment,
  ) async {
    final process = await Process.start(
      executable,
      arguments,
      environment: environment,
    );
    final stdoutFuture = process.stdout.transform(utf8.decoder).join();
    final stderrFuture = process.stderr.transform(utf8.decoder).join();
    try {
      final code = await process.exitCode.timeout(_timeout);
      return ProcessResult(
        process.pid,
        code,
        await stdoutFuture,
        await stderrFuture,
      );
    } on TimeoutException {
      try {
        process.kill();
      } catch (_) {}
      try {
        await process.exitCode.timeout(const Duration(seconds: 3));
      } catch (_) {}
      try {
        await Future.wait([
          stdoutFuture.timeout(const Duration(seconds: 1), onTimeout: () => ''),
          stderrFuture.timeout(const Duration(seconds: 1), onTimeout: () => ''),
        ]);
      } catch (_) {}
      rethrow;
    }
  }

  static const String script = r'''
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
Add-Type -AssemblyName System.Runtime.WindowsRuntime
$null = [Windows.Media.Ocr.OcrEngine, Windows.Foundation, ContentType=WindowsRuntime]
$null = [Windows.Graphics.Imaging.BitmapDecoder, Windows.Foundation, ContentType=WindowsRuntime]
$null = [Windows.Storage.StorageFile, Windows.Foundation, ContentType=WindowsRuntime]
$null = [Windows.Globalization.Language, Windows.Foundation, ContentType=WindowsRuntime]
$asTaskGeneric = ([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object { $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' })[0]
function Await($WinRtTask, $ResultType) {
  $asTask = $asTaskGeneric.MakeGenericMethod($ResultType)
  $netTask = $asTask.Invoke($null, @($WinRtTask))
  $netTask.Wait(-1) | Out-Null
  $netTask.Result
}
$path = $env:DOCRADAR_OCR_IMAGE
if ([string]::IsNullOrWhiteSpace($path) -or -not (Test-Path -LiteralPath $path)) { exit 3 }
$langTag = $env:DOCRADAR_OCR_LANG
$engine = $null
if (-not [string]::IsNullOrWhiteSpace($langTag)) {
  try { $engine = [Windows.Media.Ocr.OcrEngine]::TryCreateFromLanguage((New-Object Windows.Globalization.Language($langTag))) } catch { $engine = $null }
}
if ($null -eq $engine) { $engine = [Windows.Media.Ocr.OcrEngine]::TryCreateFromUserProfileLanguages() }
if ($null -eq $engine) { exit 4 }
$file = Await ([Windows.Storage.StorageFile]::GetFileFromPathAsync($path)) ([Windows.Storage.StorageFile])
$stream = Await ($file.OpenAsync([Windows.Storage.FileAccessMode]::Read)) ([Windows.Storage.Streams.IRandomAccessStream])
try {
  $decoder = Await ([Windows.Graphics.Imaging.BitmapDecoder]::CreateAsync($stream)) ([Windows.Graphics.Imaging.BitmapDecoder])
  $bitmap = Await ($decoder.GetSoftwareBitmapAsync()) ([Windows.Graphics.Imaging.SoftwareBitmap])
  $result = Await ($engine.RecognizeAsync($bitmap)) ([Windows.Media.Ocr.OcrResult])
  $lines = @()
  foreach ($line in $result.Lines) { $lines += (($line.Words | ForEach-Object { $_.Text }) -join ' ') }
  $text = ($lines -join "`n")
  $outPath = $env:DOCRADAR_OCR_OUT
  if (-not [string]::IsNullOrWhiteSpace($outPath)) {
    [System.IO.File]::WriteAllText($outPath, $text, (New-Object System.Text.UTF8Encoding($false)))
  } else {
    [Console]::Out.Write($text)
  }
} finally { $stream.Dispose() }
''';

  static List<int> _utf16LeCodeUnits(String source) {
    final out = <int>[];
    for (final unit in source.codeUnits) {
      out.add(unit & 0xff);
      out.add((unit >> 8) & 0xff);
    }
    return out;
  }

  /// Maps the OCR language selection (`rus+eng`, `rus`, `eng`) to a WinRT
  /// BCP-47 language tag. `ru-RU` also recognizes Latin text, so mixed
  /// Russian+English documents use the Russian model on Windows.
  static String languageTagFor(String languages) {
    final normalized = languages.toLowerCase();
    if (normalized.contains('rus')) return windowsOcrLanguage;
    if (normalized.contains('eng')) return 'en-US';
    return windowsOcrLanguage;
  }

  /// `-EncodedCommand` payload: Base64 of UTF-16LE script text.
  static String get encodedCommand => base64.encode(_utf16LeCodeUnits(script));

  static String normalizeOutput(String raw) {
    var text = raw;
    if (text.startsWith('\uFEFF')) text = text.substring(1);
    return text
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .split('\n')
        .map((line) => line.trimRight())
        .join('\n')
        .trim();
  }

  /// Recognizes text in [image] via WinRT. Returns `null` when the bridge is
  /// unavailable or PowerShell failed/timed out (caller may fall back to
  /// Tesseract); returns `''` when the engine ran but found no text.
  Future<String?> recognizeFile(
    File image, {
    String language = windowsOcrLanguage,
  }) async {
    if (!isSupported) return null;
    if (!image.existsSync()) return null;
    // OCR text is written by PowerShell into a UTF-8 sibling file inside the
    // caller's isolated temp directory (avoids Windows console codepage
    // mangling of Cyrillic) and is deleted in `finally`.
    final output = File('${image.path}.ocr.txt');
    try {
      if (output.existsSync()) output.deleteSync();
      final arguments = [
        '-NoProfile',
        '-NonInteractive',
        '-ExecutionPolicy',
        'Bypass',
        '-EncodedCommand',
        encodedCommand,
      ];
      final environment = {
        'DOCRADAR_OCR_IMAGE': image.path,
        'DOCRADAR_OCR_LANG': language,
        'DOCRADAR_OCR_OUT': output.path,
      };
      final inject = _runProcess;
      final result = inject != null
          ? await inject(
              'powershell.exe',
              arguments,
              environment,
            ).timeout(_timeout)
          : await _runManaged('powershell.exe', arguments, environment);
      if (result.exitCode != 0) return null;
      if (output.existsSync()) {
        final text = await output.readAsString(encoding: utf8);
        return normalizeOutput(text);
      }
      final raw = result.stdout is String
          ? result.stdout as String
          : utf8.decode(result.stdout as List<int>, allowMalformed: true);
      return normalizeOutput(raw);
    } catch (_) {
      return null;
    } finally {
      try {
        if (output.existsSync()) output.deleteSync();
      } catch (_) {}
    }
  }
}
