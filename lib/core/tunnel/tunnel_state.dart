/// Tunnel publication mode supported by [TunnelManager].
enum TunnelMode { quick, named, tailscale }

/// Lifecycle state of the public tunnel.
enum TunnelStatus { offline, starting, online, error }

/// Immutable snapshot of the tunnel status.
class TunnelState {
  const TunnelState({
    this.status = TunnelStatus.offline,
    this.mode,
    this.publicUrl,
    this.localUrl,
    this.message,
    this.updatedAt,
    this.restartCount = 0,
  });

  static const Object _unset = Object();

  final TunnelStatus status;
  final TunnelMode? mode;
  final String? publicUrl;
  final String? localUrl;
  final String? message;
  final DateTime? updatedAt;
  final int restartCount;

  TunnelState copyWith({
    TunnelStatus? status,
    Object? mode = _unset,
    Object? publicUrl = _unset,
    Object? localUrl = _unset,
    Object? message = _unset,
    Object? updatedAt = _unset,
    int? restartCount,
  }) {
    return TunnelState(
      status: status ?? this.status,
      mode: identical(mode, _unset) ? this.mode : mode as TunnelMode?,
      publicUrl: identical(publicUrl, _unset)
          ? this.publicUrl
          : publicUrl as String?,
      localUrl: identical(localUrl, _unset)
          ? this.localUrl
          : localUrl as String?,
      message: identical(message, _unset) ? this.message : message as String?,
      updatedAt: identical(updatedAt, _unset)
          ? this.updatedAt
          : updatedAt as DateTime?,
      restartCount: restartCount ?? this.restartCount,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is TunnelState &&
        other.status == status &&
        other.mode == mode &&
        other.publicUrl == publicUrl &&
        other.localUrl == localUrl &&
        other.message == message &&
        other.updatedAt == updatedAt &&
        other.restartCount == restartCount;
  }

  @override
  int get hashCode => Object.hash(
    status,
    mode,
    publicUrl,
    localUrl,
    message,
    updatedAt,
    restartCount,
  );

  @override
  String toString() {
    return 'TunnelState(status: $status, mode: $mode, publicUrl: $publicUrl, '
        'localUrl: $localUrl, message: $message, updatedAt: $updatedAt, '
        'restartCount: $restartCount)';
  }
}
