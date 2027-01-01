import 'dart:io';
import 'dart:typed_data';

typedef _Range = ({BigInt start, BigInt end});

final _decimal = RegExp(r'^(0|[1-9][0-9]{0,2})$');

/// As strict as Go's netip.ParsePrefix, since the core fails a whole config or
/// update on one CIDR that parser refuses.
bool isCidr(String value) {
  final slash = value.lastIndexOf('/');
  if (slash < 0) {
    return false;
  }
  final address = value.substring(0, slash);
  final prefix = value.substring(slash + 1);
  if (!_decimal.hasMatch(prefix) || address.contains('%')) {
    return false;
  }
  final int bits;
  if (address.contains(':')) {
    final parsed = InternetAddress.tryParse(address);
    if (parsed?.type != InternetAddressType.IPv6 || address.trim() != address) {
      return false;
    }
    bits = 128;
  } else {
    final octets = address.split('.');
    if (octets.length != 4 ||
        octets.any(
          (octet) => !_decimal.hasMatch(octet) || int.parse(octet) > 255,
        )) {
      return false;
    }
    bits = 32;
  }
  return int.parse(prefix) <= bits;
}

/// Android 17's list; unique local IPv6 falls under its on-link routes.
final _localNetwork = _parseAll(const [
  '10.0.0.0/8',
  '100.64.0.0/10',
  '169.254.0.0/16',
  '172.16.0.0/12',
  '192.168.0.0/16',
  'fc00::/7',
  'fe80::/10',
]);

bool isLocalNetworkHost(String host) {
  if (host.endsWith('.local')) return true;
  final raw = InternetAddress.tryParse(host.split('%').first)?.rawAddress;
  if (raw == null) return false;
  final value = _number(raw);
  return _localNetwork[raw.length * 8]!.any(
    (range) => range.start <= value && value <= range.end,
  );
}

BigInt _number(Uint8List bytes) => bytes.fold<BigInt>(
  BigInt.zero,
  (value, byte) => (value << 8) | BigInt.from(byte),
);

enum VpnAddressError { invalid, noRoom }

VpnAddressError? vpnAddressError(String value, {required bool ipv6}) {
  if (value.isEmpty) return null;
  if (!isCidr(value)) return VpnAddressError.invalid;
  final ip = InternetAddress(value.split('/').first);
  final number = _number(ip.rawAddress);
  if ((ip.type == InternetAddressType.IPv6) != ipv6 ||
      ip.isLoopback ||
      ip.isMulticast ||
      number == BigInt.zero ||
      (ipv6 && number >> 32 == BigInt.from(0xffff))) {
    return VpnAddressError.invalid;
  }
  final subnet = _parse(value)!;
  final next = number + BigInt.one;
  if (next > subnet.range.end ||
      (!ipv6 && (number == subnet.range.start || next == subnet.range.end))) {
    return VpnAddressError.noRoom;
  }
  final dns = InternetAddress(_format(subnet.bits, next));
  if (dns.isLoopback || dns.isMulticast) return VpnAddressError.invalid;
  return null;
}

Map<int, List<_Range>> _parseAll(Iterable<String> cidrs) {
  final ranges = <int, List<_Range>>{};
  for (final cidr in cidrs) {
    final parsed = _parse(cidr);
    if (parsed != null) {
      ranges.putIfAbsent(parsed.bits, () => []).add(parsed.range);
    }
  }
  return ranges;
}

({int bits, _Range range})? _parse(String cidr) {
  final slash = cidr.indexOf('/');
  if (slash < 0) {
    return null;
  }
  final address = InternetAddress.tryParse(cidr.substring(0, slash).trim());
  final prefix = int.tryParse(cidr.substring(slash + 1).trim());
  if (address == null || prefix == null) {
    return null;
  }
  final raw = address.rawAddress;
  final bits = raw.length * 8;
  if (prefix < 0 || prefix > bits) {
    return null;
  }
  final value = _number(raw);
  final size = BigInt.one << (bits - prefix);
  final start = value ~/ size * size;
  return (bits: bits, range: (start: start, end: start + size - BigInt.one));
}

String _format(int bits, BigInt value) {
  if (bits == 32) {
    final address = value.toInt();
    return '${address >> 24}.${(address >> 16) & 0xFF}.'
        '${(address >> 8) & 0xFF}.${address & 0xFF}';
  }
  final bytes = Uint8List(bits ~/ 8);
  for (var index = bytes.length - 1; index >= 0; index--) {
    bytes[index] = (value & BigInt.from(0xFF)).toInt();
    value >>= 8;
  }
  return InternetAddress.fromRawAddress(bytes).address;
}
