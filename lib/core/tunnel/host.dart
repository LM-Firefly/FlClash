import 'package:fl_clash/core/usage_spool.dart';
import 'package:fl_clash/core/api/channels/ffi_channel.dart';

import 'network.dart';

typedef TunnelEndpoint = ({String address, String token, int epoch});

sealed class TunnelEvent {
  const TunnelEvent();
}

sealed class TunnelStatus extends TunnelEvent {
  const TunnelStatus();
}

final class TunnelDisconnected extends TunnelStatus {
  final bool held;

  const TunnelDisconnected({this.held = false});

  @override
  bool operator ==(Object other) =>
      other is TunnelDisconnected && other.held == held;

  @override
  int get hashCode => held.hashCode;
}

final class TunnelConnecting extends TunnelStatus {
  const TunnelConnecting();
}

typedef TunnelBelow = ({String kind, String? ssid});

/// What the extension makes of the network, which it names as the host does.
typedef TunnelPause = ({bool paused, TunnelBelow? network, bool resumed});

final class TunnelNetworkSeen extends TunnelEvent {
  final TunnelBelow? network;

  const TunnelNetworkSeen(this.network);
}

final class TunnelConnected extends TunnelStatus {
  final TunnelEndpoint endpoint;
  final DateTime startedAt;
  final String networkRevision;

  /// None from an extension that does not judge the network.
  final TunnelPause? onDemand;

  /// Why MCP does not listen there, though the user has it on.
  final String? mcpFault;

  const TunnelConnected(
    this.endpoint, {
    required this.startedAt,
    required this.networkRevision,
    this.onDemand,
    this.mcpFault,
  });
}

sealed class TunnelEnd extends TunnelEvent {
  final int epoch;

  const TunnelEnd(this.epoch);
}

final class TunnelStopped extends TunnelEnd {
  const TunnelStopped(super.epoch);
}

final class TunnelLost extends TunnelEnd {
  final String? code;

  const TunnelLost(super.epoch, {this.code});
}

final class TunnelStartException implements Exception {
  final String code;
  final String message;

  const TunnelStartException(this.code, this.message);

  static const cancelledCode = 'cancelled';
  static const permissionCode = 'permission';
  static const timeoutCode = 'timeout';

  bool get cancelled => code == cancelledCode;

  @override
  String toString() => 'TunnelStartException($code, $message)';
}

/// The app is signed without the group it shares with its extension.
final class NoSharedDirectoryException implements Exception {
  const NoSharedDirectoryException();

  @override
  String toString() => 'This build shares no directory with its extension';
}

final class TunnelStopTimeout implements Exception {
  const TunnelStopTimeout();
}

/// A Core that runs in a VPN extension.
///
/// An epoch names one run of the extension and is never reused, across launches
/// of the app included. Every epoch reported in a [TunnelConnected] gets exactly
/// one [TunnelEnd], emitted before any [TunnelStatus] that follows the end of
/// that run, the [TunnelConnected] of a run replacing it included. A run that
/// ended because it was asked to is [TunnelStopped]; any other end is
/// [TunnelLost], whatever was asked of other runs. A lost socket is no end.
abstract interface class TunnelHost {
  /// One stream in the order things happened, delivered in that order to each
  /// listener. A listener gets the current [TunnelStatus] first, then each
  /// later status and [TunnelEnd]. An end is not replayed to a later listener.
  /// A run is told of again, by its epoch, when its `onDemand` changes.
  Stream<TunnelEvent> get events;

  bool get systemJudges;

  /// Ends the run there is, then starts one from [apply] and what was last
  /// given to [keep], and returns its epoch, after its [TunnelConnected].
  /// Throws when no run came up; such a run has no [TunnelEnd]. A [stop] asked
  /// meanwhile cancels it. With [held] it is left to the system, and is null.
  Future<int?> start(Map<String, Object?> apply, {bool held = false});

  /// Returns once the system has taken the tunnel down, after the run's
  /// [TunnelEnd]. Throws when the run is still going.
  Future<void> stop();

  /// Keeps what a start of the system's own is to run in step with [compose],
  /// while it holds the tunnel. A [stop] asked meanwhile cancels it.
  Future<void> leave(Future<Map<String, Object?>> Function() compose);

  /// `resumeRun` of the host, for a run the extension pauses. What became of it
  /// shows in the next [TunnelConnected].
  Future<void> resume({required bool on});

  /// For every run from now on, those the system starts by itself included.
  Future<void> keep(TunnelStanding standing);

  /// Stops the run, then forgets what was kept, the usage and how runs ended.
  /// Throws, having forgotten nothing, when the run is still going.
  Future<void> clear();

  UsageSpool get usage;

  /// The Core library in the app's own process, its Core started. Asked again
  /// after a failure.
  Future<ConcordLibrary> openOfflineCore();
}
