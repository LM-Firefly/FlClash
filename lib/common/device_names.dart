import 'dart:io';

import 'package:fl_clash/common/print.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:system/system.dart';

/// What the user calls this device, the best first. The host name of a phone is "localhost".
Future<List<String>> readDeviceNames() async => switch ((device, iosDevice)) {
  (final android?, _) => await phoneDeviceNames(android.names),
  (_, final ios?) => await phoneDeviceNames(ios.names),
  _ => hostDeviceNames(Platform.localHostname),
};

Future<List<String>> phoneDeviceNames(
  Future<List<String>> Function() names,
) async {
  try {
    return await names();
  } catch (error) {
    commonPrint.log(
      'Failed to read the device name: ${compactError(error)}',
      logLevel: LogLevel.warning,
    );
    return const [];
  }
}

List<String> hostDeviceNames(String hostName) => [hostName.split('.').first];
