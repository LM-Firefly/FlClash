import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/host/wifi_permission.dart';
import 'package:fl_clash/ui/ui.dart' show BannerLevel;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:system/system.dart';

import 'app.dart';
import 'config.dart';

part 'generated/on_demand.g.dart';

@Riverpod(keepAlive: true)
class LocationPermissions extends _$LocationPermissions {
  bool _requesting = false;
  bool _autoRequested = false;

  @protected
  WifiPermission get wifi => wifiPermission;

  @override
  WifiSsidPermission? build() => null;

  /// Only a request can tell a permanent denial apart, so a check leaves that
  /// answer in place until it sees the grant.
  Future<void> refresh() async {
    if (ref.read(isDeveloperBuildProvider)) {
      return;
    }
    final WifiSsidPermission permission;
    try {
      permission = await wifi.check();
    } catch (error) {
      commonPrint.log(
        'checkPermission error $error',
        logLevel: LogLevel.warning,
      );
      state ??= WifiSsidPermission.denied;
      return;
    }
    if (permission == WifiSsidPermission.granted ||
        state != WifiSsidPermission.permanentlyDenied) {
      state = permission;
    }
    final onDemand = ref.read(onDemandSettingProvider);
    if (!onDemand.enable || onDemand.networks.isEmpty) {
      _autoRequested = false;
      return;
    }
    if (permission != WifiSsidPermission.denied || _autoRequested) {
      return;
    }
    try {
      _autoRequested = await request() != null;
    } on PlatformException catch (error) {
      commonPrint.log(
        'requestPermission error $error',
        logLevel: LogLevel.warning,
      );
    }
  }

  /// Null while another request is showing, so only the caller that raised
  /// the prompt follows up on the answer, and where the host could not ask.
  Future<WifiSsidPermission?> request() async {
    if (_requesting) {
      return null;
    }
    _requesting = true;
    try {
      final permission = await wifi.request();
      state = permission;
      return permission;
    } on CoreMethodException catch (error) {
      dialogs.showBanner(
        userFacingErrorMessage(error, currentAppLocalizations),
        level: BannerLevel.error,
      );
      return null;
    } finally {
      _requesting = false;
    }
  }
}

@riverpod
class BatteryOptimizationIgnored extends _$BatteryOptimizationIgnored {
  bool _requesting = false;

  @protected
  PermissionsApi? get permissions => systemPermissions;

  @override
  Stream<bool> build() => permissions?.batteryExempt() ?? Stream.value(true);

  Future<void> request() async {
    final permissions = this.permissions;
    if (permissions == null || _requesting) {
      return;
    }
    _requesting = true;
    try {
      await permissions.requestBatteryExemption();
    } on PlatformException catch (error) {
      commonPrint.log(
        'requestIgnoreOptimizations error $error',
        logLevel: LogLevel.warning,
      );
    } finally {
      _requesting = false;
    }
  }
}
