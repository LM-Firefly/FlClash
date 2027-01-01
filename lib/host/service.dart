import 'package:fl_clash/common/common.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class Service {
  static Service? _instance;
  late MethodChannel methodChannel;

  @visibleForTesting
  static void resetInstance() {
    _instance = null;
  }

  factory Service() {
    _instance ??= Service._internal();
    return _instance!;
  }

  Service._internal() {
    methodChannel = const MethodChannel('$packageName/service');
  }

  /// Has the service follow the host, which it opens unless the app has.
  Future<String> init() async {
    return await methodChannel.invokeMethod<String>('init') ?? '';
  }

  /// Takes the VPN down too.
  Future<void> leaveHost() => methodChannel.invokeMethod<void>('leaveHost');

  /// Where earlier versions kept usage, which the host takes in as it starts.
  Future<String> usageDirectory() async =>
      (await methodChannel.invokeMethod<String>('usageDirectory'))!;

  /// Where the system can put the updates it downloads; null without storage.
  Future<String?> updateDirectory() =>
      methodChannel.invokeMethod<String>('updateDirectory');

  Future<void> setNotificationLiveUpdate(bool on) =>
      methodChannel.invokeMethod<void>('setNotificationLiveUpdate', on);
}

Service? get service => system.isAndroid ? Service() : null;
