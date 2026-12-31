import 'dart:io';

final _domainLabel = RegExp(
  r'^[A-Za-z0-9_]([A-Za-z0-9_-]{0,61}[A-Za-z0-9_])?$',
);

final _port = RegExp(r'^[0-9]{1,5}$');

bool _isIpv6(String value) =>
    InternetAddress.tryParse(value)?.type == InternetAddressType.IPv6;

bool isHost(String value) => value.contains(':')
    ? _isIpv6(value)
    : value.length <= 253 && value.split('.').every(_domainLabel.hasMatch);

/// mihomo starts no DNS server, and only logs why, for an address this refuses.
bool isListenAddress(String value) {
  final colon = value.lastIndexOf(':');
  if (colon < 0) return false;
  final host = value.substring(0, colon);
  final port = value.substring(colon + 1);
  final validHost = switch (host) {
    '' => true,
    _ when host.startsWith('[') && host.endsWith(']') => _isIpv6(
      host.substring(1, host.length - 1),
    ),
    _ => !host.contains(':') && isHost(host),
  };
  return validHost &&
      _port.hasMatch(port) &&
      int.parse(port) > 0 &&
      int.parse(port) <= 65535;
}
