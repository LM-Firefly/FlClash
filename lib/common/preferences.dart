import 'dart:async';
import 'dart:convert';

import 'package:fl_clash/common/boot_record.dart';
import 'package:fl_clash/common/constant.dart';
import 'package:fl_clash/common/future.dart';
import 'package:fl_clash/common/print.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

class Preferences {
  static Preferences? _instance;
  var _store = ResolveOnce(_open);

  Preferences._internal();

  static Future<SharedPreferences?> _open() async {
    try {
      return await SharedPreferences.getInstance();
    } catch (_) {
      return null;
    }
  }

  @visibleForTesting
  Future<void> rebind() async {
    _store = ResolveOnce(_open);
    await _store.value;
  }

  factory Preferences() {
    _instance ??= Preferences._internal();
    return _instance!;
  }

  /// The settings as an app from before the host kept them left them. Only
  /// `services/host` reads them, and they stay for a return to that app.
  static const _hostedKeys = [
    'config',
    'clash_config',
    'host_credential',
    'version',
    'upgradeVersion',
  ];

  /// Null where they cannot be read, which is not the same as none.
  Future<Map<String, Object?>?> hosted() async {
    final preferences = await _store.value;
    if (preferences == null) return null;
    return {for (final key in _hostedKeys) key: ?preferences.get(key)};
  }

  Future<void> clearHosted() async {
    final preferences = await _store.value;
    for (final key in _hostedKeys) {
      if (await preferences?.remove(key) != true) {
        throw StateError('$key could not be cleared');
      }
    }
  }

  Future<bool> getNotificationLiveUpdate() async {
    final preferences = await _store.value;
    return preferences?.getBool('notification_live_update') ?? false;
  }

  Future<void> setNotificationLiveUpdate(bool value) async {
    final preferences = await _store.value;
    await preferences?.setBool('notification_live_update', value);
  }

  Future<BootRecord?> getBootRecord() async {
    try {
      final sharedPreferencesIns = await _store.value;
      final raw = sharedPreferencesIns?.getString(bootRecordKey);
      if (raw == null) {
        return null;
      }
      return BootRecord.fromJson(json.decode(raw));
    } catch (e) {
      commonPrint.log(
        'getBootRecord error ${e.toString()}',
        logLevel: LogLevel.warning,
      );
      return null;
    }
  }

  Future<void> saveBootRecord(BootRecord record) async {
    final sharedPreferencesIns = await _store.value;
    await sharedPreferencesIns?.setString(bootRecordKey, json.encode(record));
  }

  /// Also clears a store that cannot be read.
  Future<void> clearPreferences() async {
    final opened = await _store.value;
    final clear =
        opened?.clear ?? SharedPreferencesStorePlatform.instance.clear;
    if (!await clear()) {
      throw StateError('The settings could not be cleared');
    }
  }
}

final preferences = Preferences();
