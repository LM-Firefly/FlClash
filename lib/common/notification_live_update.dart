import 'package:fl_clash/common/preferences.dart';
import 'package:flutter/foundation.dart';

const notificationLiveUpdateMinSdk = 36;

final notificationLiveUpdate = ValueNotifier<bool>(false);

Future<void> loadNotificationLiveUpdate() async {
  notificationLiveUpdate.value = await preferences.getNotificationLiveUpdate();
}

Future<void> setNotificationLiveUpdate(bool value) async {
  if (notificationLiveUpdate.value == value) {
    return;
  }
  notificationLiveUpdate.value = value;
  await preferences.setNotificationLiveUpdate(value);
}
