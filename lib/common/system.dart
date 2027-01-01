import 'dart:io';
import 'dart:io' as io show exit;

import 'package:bridge/bridge.dart' as bridge;
import 'package:fl_clash/common/print.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart';
import 'package:system/system.dart' show DeviceInfo;

typedef ProcessRunner =
    Future<ProcessResult> Function(String executable, List<String> arguments);

enum HostKind {
  android,
  desktop,
  tunnelExtension;

  factory HostKind.of(String operatingSystem) => switch (operatingSystem) {
    'android' => android,
    'windows' || 'macos' || 'linux' => desktop,
    'ios' || 'ohos' => tunnelExtension,
    _ => throw UnsupportedError('Unsupported platform: $operatingSystem'),
  };
}

/// What a host may lack. The pages leave out what it does.
enum HostFeature {
  tailscale,
  perAppProxy,
  processRules,
  minimizeOnExit,
  selfUpdate,
  vpnHttpProxy;

  static Set<HostFeature> of(HostKind host, {bool isOhos = false}) =>
      switch (host) {
        HostKind.android => values.toSet(),
        HostKind.desktop => values.toSet().difference(const {
          perAppProxy,
          vpnHttpProxy,
        }),
        HostKind.tunnelExtension =>
          isOhos ? const {tailscale} : const {tailscale, vpnHttpProxy},
      };
}

Never unsupportedOnHost(String feature) => throw UnsupportedError(
  '$feature is not supported on ${Platform.operatingSystem}',
);

@visibleForTesting
ProcessRunner runProcess = Process.run;

class System {
  static System? _instance;
  bool _isTV = false;

  System._internal();

  factory System() {
    _instance ??= System._internal();
    return _instance!;
  }

  HostKind get hostKind => _hostKind;
  late HostKind _hostKind = HostKind.of(Platform.operatingSystem);

  @visibleForTesting
  set hostKind(HostKind kind) => _hostKind = kind;

  late final Set<HostFeature> features = HostFeature.of(
    hostKind,
    isOhos: isOhos,
  );

  bool get isDesktop => hostKind == HostKind.desktop;

  bool get hasTunnelExtension => hostKind == HostKind.tunnelExtension;

  bool get isMobile => isAndroid || hasTunnelExtension;

  bool get isWindows => Platform.isWindows;

  bool get isMacOS => Platform.isMacOS;

  bool get isAndroid => Platform.isAndroid;

  bool get isLinux => Platform.isLinux;

  bool get isIOS => Platform.isIOS;

  bool get isOhos => Platform.operatingSystem == 'ohos';

  bool get isTV => _isTV;

  /// The OS major version: the API level on Android, the macOS major
  /// version, 10 on Windows 10 and 11 alike, and 0 elsewhere.
  Future<int> init(Future<DeviceInfo> Function() androidDevice) async {
    if (isAndroid) {
      final info = await androidDevice();
      _isTV = info.television;
      return info.sdkInt;
    }
    return bridge.osMajorVersion();
  }

  static const _inheritedAclPermissions =
      'list,search,add_file,add_subdirectory,delete,delete_child,'
      'file_inherit,directory_inherit';

  @visibleForTesting
  static List<String> aclArguments(String homeDirPath, String userName) {
    return [
      '-R',
      '+a',
      'user:$userName allow $_inheritedAclPermissions',
      homeDirPath,
    ];
  }

  Future<void> grantHomeDirAccess(String homeDirPath) async {
    if (!isMacOS) {
      return;
    }
    final userName = Platform.environment['USER'];
    if (userName == null || userName.isEmpty) {
      return;
    }
    try {
      final result = await runProcess(
        'chmod',
        aclArguments(homeDirPath, userName),
      );
      if (result.exitCode != 0) {
        commonPrint.log(
          'chmod +a exited with ${result.exitCode}: ${result.stderr.toString().trim()}',
          logLevel: LogLevel.warning,
        );
      }
    } catch (error) {
      commonPrint.log(
        'chmod +a failed: ${compactError(error)}',
        logLevel: LogLevel.warning,
      );
    }
  }

  Future<void> exit() async {
    switch (hostKind) {
      case HostKind.android:
        await SystemNavigator.pop();
      case HostKind.tunnelExtension:
        io.exit(0);
      case HostKind.desktop:
        break;
    }
  }
}

final system = System();
