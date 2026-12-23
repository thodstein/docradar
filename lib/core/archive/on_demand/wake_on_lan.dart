import 'dart:io';
import 'dart:typed_data';

/// Builds and sends Wake-on-LAN Magic Packets (UDP, port 9 by default).
class WakeOnLanService {
  /// Accepts colon/hyphen/dot separated bytes, Cisco-style dotted groups or
  /// 12 raw hex characters. Returns canonical `AA:BB:CC:DD:EE:FF`.
  static String normalizeMac(String mac) {
    final trimmed = mac.trim();
    if (trimmed.isEmpty) {
      throw const FormatException('Invalid MAC address');
    }
    final compact = trimmed.replaceAll(RegExp(r'[:\-.]'), '');
    if (!RegExp(r'^[0-9A-Fa-f]{12}$').hasMatch(compact)) {
      throw const FormatException('Invalid MAC address');
    }
    final upper = compact.toUpperCase();
    final groups = <String>[];
    for (var i = 0; i < 12; i += 2) {
      groups.add(upper.substring(i, i + 2));
    }
    return groups.join(':');
  }

  /// Magic Packet = 6 × 0xFF followed by 16 × the 6 MAC bytes (102 bytes).
  static Uint8List buildMagicPacket(String mac) {
    final normalized = normalizeMac(mac);
    final parts = normalized.split(':');
    final macBytes = Uint8List(6);
    for (var i = 0; i < 6; i++) {
      macBytes[i] = int.parse(parts[i], radix: 16);
    }
    final packet = Uint8List(102);
    for (var i = 0; i < 6; i++) {
      packet[i] = 0xFF;
    }
    for (var repeat = 0; repeat < 16; repeat++) {
      final offset = 6 + repeat * 6;
      for (var i = 0; i < 6; i++) {
        packet[offset + i] = macBytes[i];
      }
    }
    return packet;
  }

  /// Sends a Magic Packet. Network/socket errors return `false`; an invalid
  /// MAC address still raises [FormatException] before any socket is opened.
  Future<bool> send(
    String mac, {
    String broadcastAddress = '255.255.255.255',
    int port = 9,
    Future<RawDatagramSocket> Function()? socketFactory,
  }) async {
    final packet = buildMagicPacket(mac);
    RawDatagramSocket? socket;
    try {
      final factory =
          socketFactory ??
          () => RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      socket = await factory();
      socket.broadcastEnabled = true;
      final address = InternetAddress(broadcastAddress);
      socket.send(packet, address, port);
      return true;
    } catch (_) {
      return false;
    } finally {
      socket?.close();
    }
  }
}
