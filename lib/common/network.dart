import 'dart:io';

import 'package:flutter/foundation.dart';

typedef NetworkInterfaceLister =
    Future<List<NetworkInterface>> Function({bool includeLoopback});

@visibleForTesting
NetworkInterfaceLister listNetworkInterfaces =
    ({bool includeLoopback = false}) async => [
      // Listing both at once lets through the address without a family that
      // macOS reports while an interface goes, and Dart aborts on it.
      for (final type in const [
        InternetAddressType.IPv4,
        InternetAddressType.IPv6,
      ])
        ...await NetworkInterface.list(
          includeLoopback: includeLoopback,
          type: type,
        ),
    ];

Uri? httpUri(String text) {
  final uri = Uri.tryParse(text);
  return uri != null &&
          (uri.isScheme('http') || uri.isScheme('https')) &&
          uri.host.isNotEmpty
      ? uri
      : null;
}

extension NetworkInterfaceExt on NetworkInterface {
  bool get isWifi {
    final nameLowCase = name.toLowerCase();
    if (nameLowCase.contains('wlan') ||
        nameLowCase.contains('wi-fi') ||
        nameLowCase == 'en0' ||
        nameLowCase == 'eth0') {
      return true;
    }

    return false;
  }

  /// Of a device whose hotspot is on, the side the others are on.
  bool get isIosHotspot =>
      defaultTargetPlatform == TargetPlatform.iOS && name.startsWith('bridge');

  bool get includesIPv4 {
    return addresses.any((addr) => addr.isIPv4);
  }
}

extension InternetAddressExt on InternetAddress {
  bool get isIPv4 {
    return type == InternetAddressType.IPv4;
  }
}

/// Never the one of [tun], where no other device is.
Future<String?> getLocalIpAddress({String? tun}) async {
  final List<NetworkInterface> interfaces =
      await listNetworkInterfaces(includeLoopback: false)
        ..sort((a, b) {
          if (a.isWifi && !b.isWifi) return -1;
          if (!a.isWifi && b.isWifi) return 1;
          if (a.isIosHotspot && !b.isIosHotspot) return -1;
          if (!a.isIosHotspot && b.isIosHotspot) return 1;
          if (a.includesIPv4 && !b.includesIPv4) return -1;
          if (!a.includesIPv4 && b.includesIPv4) return 1;
          return 0;
        });
  for (final interface in interfaces) {
    final addresses = interface.addresses;
    if (addresses.isEmpty || interface.name == tun) {
      continue;
    }
    addresses.sort((a, b) {
      if (a.isIPv4 && !b.isIPv4) return -1;
      if (!a.isIPv4 && b.isIPv4) return 1;
      return 0;
    });
    return addresses.first.address;
  }
  return '';
}
