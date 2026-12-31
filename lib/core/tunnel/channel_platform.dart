import 'package:fl_clash/common/common.dart';
import 'package:flutter/services.dart';

import 'host.dart';
import 'snapshot.dart';
import 'snapshot_host.dart';

const _messageTimeout = Duration(seconds: 5);

/// A start the native half refuses keeps the code it gave.
abstract class ChannelTunnelPlatform implements TunnelPlatform {
  static const _channel = MethodChannel('$packageName/tunnel');
  static const _events = EventChannel('$packageName/tunnel/snapshots');

  const ChannelTunnelPlatform();

  @override
  Stream<TunnelSnapshot> get snapshots =>
      _events.receiveBroadcastStream().map((event) {
        final values = (event as Map).cast<String, String?>();
        final record = values['record'];
        return (
          vpn: TunnelVpn.values.byName(values['vpn']!),
          record: record == null ? null : TunnelRecord.tryParse(record),
          ruled: systemJudges ? _ruledOf(values) : null,
        );
      });

  static TunnelRuled _ruledOf(Map<String, String?> values) => (
    held: values['held'] != null,
    network: switch (values['network']) {
      null => null,
      final kind => (kind: kind, ssid: values['ssid']),
    },
  );

  @override
  bool get systemJudges => false;

  @override
  Future<void> start(String request, {bool held = false}) async {
    try {
      await _channel.invokeMethod<void>(held ? 'hold' : 'start', request);
    } on PlatformException catch (error) {
      throw TunnelStartException(error.code, error.message ?? error.code);
    }
  }

  @override
  Future<void> stop() => _channel.invokeMethod<void>('stop');

  @override
  Future<void> resume({required bool on}) => _tell('resume', on);

  @override
  Future<String> sharedDirectory() async {
    final directory = await _channel.invokeMethod<String>('sharedDirectory');
    if (directory == null) {
      throw const NoSharedDirectoryException();
    }
    return directory;
  }

  @override
  Future<void> standingChanged() => _tell('standingChanged');

  @override
  Future<void> takeUsage() => _tell('takeUsage');

  /// An extension that ends before it answers may leave the call without one.
  Future<void> _tell(String message, [Object? argument]) =>
      _channel.invokeMethod<void>(message, argument).timeout(_messageTimeout);
}
