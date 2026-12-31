import 'package:fl_clash/common/system.dart';
import 'package:system/system.dart';

import 'app_host.dart';
import 'run.dart';

export 'run.dart' show WifiSsidPermission;

typedef WifiPermission = ({
  Future<WifiSsidPermission> Function() check,
  Future<WifiSsidPermission> Function() request,
});

/// Only the permission: the host reads the name, and on Android `WifiNames`.
final WifiPermission wifiPermission = switch (system.hostKind) {
  HostKind.android => androidWifiPermission(systemPermissions!),
  // The system gives the permission to the program that reads the name.
  HostKind.desktop => (
    check: () => host.client.wifiPermission(asks: false),
    request: () => host.client.wifiPermission(asks: true),
  ),
  HostKind.tunnelExtension => (check: _withheld, request: _withheld),
};

WifiPermission androidWifiPermission(PermissionsApi permissions) => (
  check: () async => _of(await permissions.wifiName()),
  request: () async => _of(await permissions.requestWifiName()),
);

WifiSsidPermission _of(WifiNamePermission permission) => switch (permission) {
  WifiNamePermission.granted => WifiSsidPermission.granted,
  WifiNamePermission.denied => WifiSsidPermission.denied,
  WifiNamePermission.permanentlyDenied => WifiSsidPermission.permanentlyDenied,
};

Future<WifiSsidPermission> _withheld() async => WifiSsidPermission.denied;
