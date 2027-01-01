import 'dart:io';

import 'package:bridge/bridge.dart';
import 'package:fl_clash/common/constant.dart';
import 'package:fl_clash/common/device_names.dart';
import 'package:fl_clash/common/mitm_module_file.dart';
import 'package:fl_clash/common/print.dart';
import 'package:fl_clash/common/system.dart';
import 'package:fl_clash/core/tunnel/core_tunnel.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/host/service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' show basename;

/// The bundle the Core embeds, which CI and `make ca-bundle` fill.
Future<String> loadBundledRoots() async {
  try {
    return await rootBundle.loadString(
      'concord/assets/ca-certificates.crt',
      cache: false,
    );
  } catch (error) {
    commonPrint.log(
      'The bundled certificates are not read: ${compactError(error)}',
      logLevel: LogLevel.warning,
    );
    return '';
  }
}

/// [systemVersion] is the API level on Android.
Future<CoreDevice> readCoreDevice({
  required String userAgent,
  required String packageName,
  required int systemVersion,
}) async => CoreDevice(
  os: Platform.operatingSystem,
  developerBuild: developerBuild,
  debug: kDebugMode,
  userAgent: userAgent,
  deviceNames: await readDeviceNames(),
  language: mitmModuleLanguage,
  systemVersion: mitmModuleSystemVersion,
  sdkInt: system.isAndroid ? systemVersion : null,
  ownApp: system.isMobile ? packageName : basename(Platform.resolvedExecutable),
  keptUsage:
      await service?.usageDirectory() ??
      await tunnelHost?.usage.usageDirectory(),
  updates: await service?.updateDirectory(),
  roots: await loadBundledRoots(),
);
