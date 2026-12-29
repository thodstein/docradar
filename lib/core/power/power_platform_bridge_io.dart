import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

import 'power_models.dart';
import 'power_platform_bridge.dart';

PowerPlatformBridge createPlatformPowerBridge() => IoPowerPlatformBridge();

// Win32 structs & constants for UserActivityGuard and BatteryGuard.
const int _esContinuous = 0x80000000;
const int _esSystemRequired = 0x00000001;

final class _LastInputInfo extends Struct {
  @Uint32()
  external int cbSize;
  @Uint32()
  external int dwTime;
}

final class _SystemPowerStatus extends Struct {
  @Uint8()
  external int acLineStatus;
  @Uint8()
  external int batteryFlag;
  @Uint8()
  external int batteryLifePercent;
  @Uint8()
  external int systemStatusFlag;
  @Uint32()
  external int batteryLifeTime;
  @Uint32()
  external int batteryFullLifeTime;
}

typedef _SetThreadExecutionStateNative = Uint32 Function(Uint32 esFlags);
typedef _SetThreadExecutionStateDart = int Function(int esFlags);
typedef _GetTickCountNative = Uint32 Function();
typedef _GetTickCountDart = int Function();
typedef _GetLastInputInfoNative = Int32 Function(Pointer<_LastInputInfo> plii);
typedef _GetLastInputInfoDart = int Function(Pointer<_LastInputInfo> plii);
typedef _GetSystemPowerStatusNative =
    Int32 Function(Pointer<_SystemPowerStatus> lpStatus);
typedef _GetSystemPowerStatusDart =
    int Function(Pointer<_SystemPowerStatus> lpStatus);

class IoPowerPlatformBridge implements PowerPlatformBridge {
  @override
  bool get isSupported => Platform.isWindows;

  @override
  Future<void> setKeepAwake(bool keepAwake) async {
    if (!Platform.isWindows) return;
    try {
      final kernel32 = DynamicLibrary.open('kernel32.dll');
      final setState = kernel32.lookupFunction<
        _SetThreadExecutionStateNative,
        _SetThreadExecutionStateDart
      >('SetThreadExecutionState');
      setState(keepAwake ? (_esContinuous | _esSystemRequired) : _esContinuous);
    } catch (_) {}
  }

  @override
  Future<Duration> getIdleDuration() async {
    if (!Platform.isWindows) return Duration.zero;
    try {
      final user32 = DynamicLibrary.open('user32.dll');
      final kernel32 = DynamicLibrary.open('kernel32.dll');
      final getLastInput = user32
          .lookupFunction<_GetLastInputInfoNative, _GetLastInputInfoDart>(
            'GetLastInputInfo',
          );
      final getTicks = kernel32
          .lookupFunction<_GetTickCountNative, _GetTickCountDart>(
            'GetTickCount',
          );
      final info = calloc<_LastInputInfo>();
      try {
        info.ref.cbSize = sizeOf<_LastInputInfo>();
        if (getLastInput(info) == 0) return Duration.zero;
        final now = getTicks();
        final diffMs = (now - info.ref.dwTime) & 0xFFFFFFFF;
        return Duration(milliseconds: diffMs);
      } finally {
        calloc.free(info);
      }
    } catch (_) {
      return Duration.zero;
    }
  }

  @override
  Future<BatteryStatus> getBatteryStatus() async {
    if (!Platform.isWindows) {
      return const BatteryStatus(
        hasBattery: false,
        onAcPower: true,
        percent: 100,
      );
    }
    try {
      final kernel32 = DynamicLibrary.open('kernel32.dll');
      final getPower = kernel32.lookupFunction<
        _GetSystemPowerStatusNative,
        _GetSystemPowerStatusDart
      >('GetSystemPowerStatus');
      final st = calloc<_SystemPowerStatus>();
      try {
        if (getPower(st) == 0) {
          return const BatteryStatus(
            hasBattery: false,
            onAcPower: true,
            percent: 100,
          );
        }
        final hasBattery =
            st.ref.batteryFlag != 128 && st.ref.batteryFlag != 255;
        final onAc = st.ref.acLineStatus == 1;
        final pct =
            st.ref.batteryLifePercent <= 100 ? st.ref.batteryLifePercent : 100;
        return BatteryStatus(
          hasBattery: hasBattery,
          onAcPower: onAc,
          percent: hasBattery ? pct : 100,
        );
      } finally {
        calloc.free(st);
      }
    } catch (_) {
      return const BatteryStatus(
        hasBattery: false,
        onAcPower: true,
        percent: 100,
      );
    }
  }

  @override
  Future<PowerCapabilitiesReport> diagnoseCapabilities() async {
    if (!Platform.isWindows) {
      return const PowerCapabilitiesReport(
        supported: false,
        supportsS0ModernStandby: false,
        supportsS3Sleep: false,
        supportsS4Hibernate: false,
        wakeTimersEnabled: false,
        rawOutput: 'Доступно только на Windows.',
      );
    }
    try {
      final res = await Process.run('powercfg', ['/a']);
      final out = '${res.stdout}\n${res.stderr}'.trim();
      final lower = out.toLowerCase();
      final s0 = lower.contains('s0') && !lower.contains('not supported');
      final s3 = lower.contains('(s3)') || lower.contains('standby (s3)');
      final s4 =
          lower.contains('hibernate') ||
          lower.contains('гибернация') &&
              !lower.contains('гибернация не включена');
      final wakeRes = await Process.run('powercfg', [
        '/q',
        'SCHEME_CURRENT',
        'SUB_SLEEP',
        'RTCWAKE',
      ]);
      final wakeOut = '${wakeRes.stdout}'.toLowerCase();
      final wakeEnabled = wakeOut.contains('0x00000001') ||
          wakeOut.contains('0x00000002');
      return PowerCapabilitiesReport(
        supported: true,
        supportsS0ModernStandby: s0,
        supportsS3Sleep: s3,
        supportsS4Hibernate: s4,
        wakeTimersEnabled: wakeEnabled,
        rawOutput: out.length > 1000 ? '${out.substring(0, 1000)}…' : out,
      );
    } catch (e) {
      return PowerCapabilitiesReport(
        supported: true,
        supportsS0ModernStandby: false,
        supportsS3Sleep: false,
        supportsS4Hibernate: false,
        wakeTimersEnabled: false,
        rawOutput: 'Ошибка диагностики powercfg: $e',
      );
    }
  }

  @override
  Future<OneClickSetupResult> runOneClickPowerSetup({
    DateTime? nextWakeUtc,
    String? executablePath,
  }) async {
    final steps = <({String name, bool ok, String message})>[];
    if (!Platform.isWindows) {
      return OneClickSetupResult(
        ok: false,
        steps: const [
          (name: 'Платформа', ok: false, message: 'Доступно только на Windows.'),
        ],
        capabilities: await diagnoseCapabilities(),
      );
    }

    // 1. Enable RTC wake timers in current AC power scheme.
    try {
      final r1 = await Process.run('powercfg', [
        '/setacvalueindex',
        'SCHEME_CURRENT',
        'SUB_SLEEP',
        'RTCWAKE',
        '1',
      ]);
      final r2 = await Process.run('powercfg', [
        '/setactive',
        'SCHEME_CURRENT',
      ]);
      final ok = r1.exitCode == 0 && r2.exitCode == 0;
      steps.add((
        name: 'Таймеры пробуждения (RTCWAKE)',
        ok: ok,
        message: ok
            ? 'Таймеры пробуждения включены в активной схеме питания.'
            : 'Требуются права администратора (код ${r1.exitCode}/${r2.exitCode}).',
      ));
    } catch (e) {
      steps.add((
        name: 'Таймеры пробуждения (RTCWAKE)',
        ok: false,
        message: '$e',
      ));
    }

    // 2. Ensure hibernation (hiberfil.sys) is enabled.
    try {
      final r = await Process.run('powercfg', ['/hibernate', 'on']);
      steps.add((
        name: 'Гибернация (S4)',
        ok: r.exitCode == 0,
        message: r.exitCode == 0
            ? 'Режим гибернации (S4) активирован.'
            : 'Не удалось включить гибернацию (код ${r.exitCode}).',
      ));
    } catch (e) {
      steps.add((name: 'Гибернация (S4)', ok: false, message: '$e'));
    }

    // 3. Register Task Scheduler backup wake trigger (-WakeToRun) if requested.
    if (nextWakeUtc != null) {
      try {
        final localWake = nextWakeUtc.toLocal();
        final exe = (executablePath ?? Platform.resolvedExecutable)
            .replaceAll("'", "''");
        final iso = localWake.toIso8601String();
        final ps =
            "\$a = New-ScheduledTaskAction -Execute '$exe' -Argument '--wake-window'; "
            "\$t = New-ScheduledTaskTrigger -Once -At ([datetime]'$iso'); "
            "\$s = New-ScheduledTaskSettingsSet -WakeToRun -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries; "
            "Register-ScheduledTask -TaskName 'DocRadarAutoWake' -Action \$a -Trigger \$t -Settings \$s -Force | Out-Null";
        final r = await Process.run('powershell', [
          '-NoProfile',
          '-NonInteractive',
          '-Command',
          ps,
        ]);
        steps.add((
          name: 'Планировщик заданий (WakeToRun)',
          ok: r.exitCode == 0,
          message: r.exitCode == 0
              ? 'Задача DocRadarAutoWake создана на $iso.'
              : 'Ошибка регистрации задачи (код ${r.exitCode}).',
        ));
      } catch (e) {
        steps.add((
          name: 'Планировщик заданий (WakeToRun)',
          ok: false,
          message: '$e',
        ));
      }
    }

    final caps = await diagnoseCapabilities();
    steps.add((
      name: 'Диагностика S0/S3/S4',
      ok: caps.supported,
      message:
          'S0: ${caps.supportsS0ModernStandby ? 'да' : 'нет'}, '
          'S3: ${caps.supportsS3Sleep ? 'да' : 'нет'}, '
          'S4: ${caps.supportsS4Hibernate ? 'да' : 'нет'}, '
          'RTC Wake: ${caps.wakeTimersEnabled ? 'вкл' : 'выкл'}.',
    ));

    return OneClickSetupResult(
      ok: steps.every((s) => s.ok),
      steps: steps,
      capabilities: caps,
    );
  }

  @override
  Future<bool> enterPowerState(TargetPowerState target) async {
    if (!Platform.isWindows) return false;
    try {
      final res = switch (target) {
        TargetPowerState.hibernate => await Process.run('shutdown', ['/h']),
        TargetPowerState.sleep => await Process.run('rundll32.exe', [
          'powrprof.dll,SetSuspendState',
          '0,1,0',
        ]),
        TargetPowerState.shutdown => await Process.run('shutdown', [
          '/s',
          '/t',
          '5',
        ]),
      };
      return res.exitCode == 0;
    } catch (_) {
      return false;
    }
  }
}
