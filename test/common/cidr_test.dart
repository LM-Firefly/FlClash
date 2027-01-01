import 'package:fl_clash/common/cidr.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a VPN subnet needs room for the interface and the next DNS host', () {
    for (final text in [
      '10.0.0.0/24',
      '10.0.0.2/30',
      '10.0.0.3/30',
      '10.0.0.0/31',
      '10.0.0.1/32',
      'fd11::3/126',
      'fd11::1/128',
    ]) {
      expect(
        vpnAddressError(text, ipv6: text.contains(':')),
        VpnAddressError.noRoom,
        reason: text,
      );
    }
    expect(vpnAddressError('fd11::2/127', ipv6: true), isNull);
  });

  test(
    'VPN inputs accept blank and reject wrong families and malformed CIDRs',
    () {
      VpnAddressError? error(String text, bool ipv6) =>
          vpnAddressError(text, ipv6: ipv6);
      expect(error('', false), isNull);
      expect(error('198.19.0.8/16', false), isNull);
      expect(error('fd12::ffff/96', true), isNull);
      for (final text in [
        'localhost/24',
        '10.0.0.1/33',
        '127.0.0.1/8',
        'fd11::1/24',
      ]) {
        expect(error(text, false), VpnAddressError.invalid, reason: text);
      }
      for (final text in [
        'fd11::1/129',
        '::/126',
        '::ffff:10.0.0.1/120',
        '10.0.0.1/24',
      ]) {
        expect(error(text, true), VpnAddressError.invalid, reason: text);
      }
    },
  );

  test('a CIDR is read as strictly as the core reads a prefix', () {
    for (final value in [
      '192.168.1.5/24',
      '0.0.0.0/0',
      'fd00::/8',
      '::ffff:1.2.3.4/96',
    ]) {
      expect(isCidr(value), isTrue, reason: value);
    }
    for (final value in [
      '192.168.1.5',
      '192.168.1.0/33',
      '192.168.01.0/24',
      '192.168.1.0/024',
      ' 10.0.0.0/8',
      '10.0.0.0/8 ',
      '10.0.0/8',
      'fe80::1%eth0/64',
      'fd00::/129',
    ]) {
      expect(isCidr(value), isFalse, reason: value);
    }
  });
}
