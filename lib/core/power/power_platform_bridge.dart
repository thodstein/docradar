import 'power_models.dart';
import 'power_platform_bridge_stub.dart'
    if (dart.library.io) 'power_platform_bridge_io.dart';

/// Cross-platform bridge for Windows autonomous power management (TZ v2.0 §2).
/// Uses Win32 FFI (`kernel32.dll`, `user32.dll`) and `powercfg` / Task
/// Scheduler on Windows, with safe no-op fallbacks on Android and Web.
abstract interface class PowerPlatformBridge {
  factory PowerPlatformBridge() => createPlatformPowerBridge();

  bool get isSupported;
  Future<void> setKeepAwake(bool keepAwake);
  Future<Duration> getIdleDuration();
  Future<BatteryStatus> getBatteryStatus();
  Future<PowerCapabilitiesReport> diagnoseCapabilities();
  Future<OneClickSetupResult> runOneClickPowerSetup({
    DateTime? nextWakeUtc,
    String? executablePath,
  });
  Future<bool> enterPowerState(TargetPowerState target);
}
