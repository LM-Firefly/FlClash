import 'package:fl_clash/common/preferences.dart';
import 'package:flutter/foundation.dart';

/// The lowest Android API level that reads a Live Update request.
const notificationLiveUpdateMinSdk = 36;

/// Android 16 Live Update request for the ongoing VPN notification.
class NotificationLiveUpdate {
  static NotificationLiveUpdate? _instance;

  NotificationLiveUpdate._internal();

  factory NotificationLiveUpdate() {
    _instance ??= NotificationLiveUpdate._internal();
    return _instance!;
  }

  final ValueNotifier<bool> enabled = ValueNotifier(false);

  Future<void> load() async {
    enabled.value = await preferences.getNotificationLiveUpdate();
  }

  Future<void> set(bool value) async {
    if (enabled.value == value) {
      return;
    }
    enabled.value = value;
    await preferences.setNotificationLiveUpdate(value);
  }
}

final notificationLiveUpdate = NotificationLiveUpdate();
