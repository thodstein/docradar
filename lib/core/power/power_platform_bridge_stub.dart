import 'power_models.dart';
import 'power_platform_bridge.dart';

PowerPlatformBridge createPlatformPowerBridge() =>
    const _StubPowerPlatformBridge();

class _StubPowerPlatformBridge implements PowerPlatformBridge {
  const _StubPowerPlatformBridge();

  @override
  bool get isSupported => false;

  @override
  Future<void> setKeepAwake(bool keepAwake) async {}

  @override
  Future<Duration> getIdleDuration() async => Duration.zero;

  @override
  Future<BatteryStatus> getBatteryStatus() async => const BatteryStatus(
    hasBattery: false,
    onAcPower: true,
    percent: 100,
  );

  @override
  Future<PowerCapabilitiesReport> diagnoseCapabilities() async =>
      const PowerCapabilitiesReport(
        supported: false,
        supportsS0ModernStandby: false,
        supportsS3Sleep: false,
        supportsS4Hibernate: false,
        wakeTimersEnabled: false,
        rawOutput: 'Автономное управление питанием доступно только на Windows.',
      );

  @override
  Future<OneClickSetupResult> runOneClickPowerSetup({
    DateTime? nextWakeUtc,
    String? executablePath,
  }) async => OneClickSetupResult(
    ok: false,
    steps: const [
      (
        name: 'Платформа',
        ok: false,
        message: 'Доступно только на Windows 10/11.',
      ),
    ],
    capabilities: await diagnoseCapabilities(),
  );

  @override
  Future<bool> enterPowerState(TargetPowerState target) async => false;
}
