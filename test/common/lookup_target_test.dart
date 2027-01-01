import 'package:fl_clash/common/lookup_target.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a domain, an address or a URL gives its host and port', () {
    for (final (input, host, port) in [
      (' Example.com ', 'example.com', 443),
      ('example.com:8443', 'example.com', 8443),
      ('http://example.com/a?b=c', 'example.com', 80),
      ('https://user:pass@example.com:444/a', 'example.com', 444),
      ('https://中文.example/路径', '中文.example', 443),
      ('_dmarc.example.com', '_dmarc.example.com', 443),
      ('example.com.', 'example.com', 443),
      ('https://中文.example。/', '中文.example', 443),
      ('HTTP://example.com', 'example.com', 80),
      ('192.0.2.1', '192.0.2.1', 443),
      ('192.0.2.1:53', '192.0.2.1', 53),
      ('2001:db8::1', '2001:db8::1', 443),
      ('https://[2001:db8::1]:8443/', '2001:db8::1', 8443),
    ]) {
      final target = lookupTargetOf(input);
      expect((target?.host, target?.port), (host, port), reason: input);
      expect(
        target?.isAddress,
        host.startsWith('192.') || host.startsWith('2001:'),
        reason: input,
      );
    }
  });

  test('what names no host gives nothing', () {
    for (final input in [
      '',
      'not a domain',
      'https://',
      '.',
      'ss://YWVzOnRlc3RAMTkyLjAuMi4xOjgzODg=',
      'example.com:0',
      'example.com:70000',
      'example.com:port',
      'http://%ff/',
    ]) {
      expect(lookupTargetOf(input), isNull, reason: input);
    }
  });
}
