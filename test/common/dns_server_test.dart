import 'package:fl_clash/common/dns_server.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:test/test.dart';

void main() {
  group('a server left as it was read is written back as it was', () {
    for (final text in [
      '223.5.5.5',
      'udp://8.8.8.8:53',
      'tcp://1.1.1.1',
      'TLS://1.1.1.1:853#Auto',
      'https://dns.google/dns-query#Proxy%201&ecs=1.2.3.0/24',
      'https://dns.google/dns-query#h3=true&Auto',
      'http://dns.example/dns-query',
      'https://dns.google/dns-query#h3=false&skip-cert-verify=true',
      'tls://1.1.1.1#My Group',
      'quic://[2001:db8::1]:853',
      '2001:db8::1',
      'system',
      'system://',
      'dhcp://en0',
      'easytier://Mesh',
      'htps://dns.google',
      'ts://Auto/x',
      'rcode://success',
      'tls://1.1.1.1#A&B',
      'tls://1.1.1.1#%zz',
      ' 1.1.1.1 ',
      '',
    ]) {
      test('"$text"', () => expect(DnsServer.parse(text).text, text));
    }
  });

  test('takes a server apart as the Core does', () {
    final server = DnsServer.parse(
      'https://dns.google/dns-query#ecs=1.2.3.0/24&h3=true&Proxy%201',
    );

    expect(server.protocol, 'HTTP/3');
    expect(server.address, 'https://dns.google/dns-query');
    expect(server.host, 'dns.google/dns-query');
    expect(server.exit, 'Proxy 1');
    expect(server.params, ['ecs=1.2.3.0/24', 'h3=true']);
    for (final (text, protocol, host) in [
      ('8.8.8.8', 'UDP', '8.8.8.8'),
      ('tcp://8.8.8.8:53', 'TCP', '8.8.8.8:53'),
      ('TLS://1.1.1.1', 'TLS', '1.1.1.1'),
      ('https://dns.google/dns-query', 'HTTPS', 'dns.google/dns-query'),
      ('quic://dns.adguard.com', 'QUIC', 'dns.adguard.com'),
    ]) {
      expect(DnsServer.parse(text).protocol, protocol);
      expect(DnsServer.parse(text).host, host);
    }
    expect(DnsServer.parse('system').isSystem, isTrue);
    expect(DnsServer.parse('system://').isSystem, isTrue);
    expect(DnsServer.parse('dhcp://system').isSystem, isTrue);
    expect(DnsServer.parse('DHCP://system').isSystem, isTrue);
    expect(DnsServer.parse('dhcp://system0').isSystem, isFalse);
    expect(DnsServer.parse('dhcp://SYSTEM').isSystem, isFalse);
  });

  test('a text no form can hold is kept whole', () {
    for (final text in [
      'dhcp://en0',
      'htps://dns.google',
      'ts://Auto/x',
      'tls://1.1.1.1#A&B',
      'tls://1.1.1.1#%zz',
      '1.1.1.1#DIRECT&',
      'https://a.com/dns-query#h3=true&h3=false',
    ]) {
      expect(DnsServer.parse(text).isWhole, isTrue, reason: text);
    }
  });

  test('a group whose name has a space or a separator is escaped', () {
    String through(String exit) =>
        DnsServer.parse('tls://1.1.1.1').copyWith(exit: () => exit).text;

    expect(through('My Group'), 'tls://1.1.1.1#My%20Group');
    expect(through('A, B; 5%'), 'tls://1.1.1.1#A%2C%20B%3B%205%25');
    expect(through('节点选择'), 'tls://1.1.1.1#节点选择');
    expect(through('流媒体 🇭🇰'), 'tls://1.1.1.1#流媒体%20🇭🇰');
    for (final exit in ['My Group', 'A, B; 5%', '节点选择', '流媒体 🇭🇰']) {
      expect(DnsServer.parse(through(exit)).exit, exit);
    }
  });

  test('a name with & or = cannot be an exit', () {
    expect(DnsServer.canName('A & B'), isFalse);
    expect(DnsServer.canName('A=B'), isFalse);
    expect(DnsServer.canName('A - B'), isTrue);
  });

  test('a changed server is written as it was typed', () {
    final server = DnsServer.parse('tls://1.1.1.1#ecs=1.2.3.0/24&Auto');

    expect(
      server.copyWith(address: ' https://dns.google/dns-query ').text,
      'https://dns.google/dns-query#ecs=1.2.3.0/24&Auto',
    );
    expect(server.copyWith(address: 'system').text, 'system');
    expect(server.copyWith(address: 'dhcp://en0').text, 'dhcp://en0');
  });

  test('what follows a # that was typed goes where it belongs', () {
    final server = DnsServer.parse('8.8.8.8#ecs=1.2.3.0/24&Auto');

    expect(
      server.withTyped('tls://1.1.1.1#My%20Group').text,
      'tls://1.1.1.1#ecs=1.2.3.0/24&My%20Group',
    );
    expect(
      server.withTyped('tls://1.1.1.1#h3=true').text,
      'tls://1.1.1.1#h3=true&Auto',
    );
    expect(
      server.withTyped('tls://1.1.1.1').text,
      'tls://1.1.1.1#ecs=1.2.3.0/24&Auto',
    );
    expect(server.withTyped('tls://1.1.1.1#A&B').text, 'tls://1.1.1.1#A&B');
  });

  test('names an opening the Core does not read', () {
    expect(DnsServer.parse('htps://a.com').unknownOpening, 'htps://');
    expect(DnsServer.parse('ts://Auto/x').unknownOpening, 'ts://');
    for (final text in ['', '8.8.8.8', 'https://a', 'dhcp://en0', 'system']) {
      expect(DnsServer.parse(text).unknownOpening, isNull, reason: text);
    }
  });

  test('says whether a server is reached by its IP address', () {
    for (final (text, isIp) in [
      ('223.5.5.5', true),
      ('223.5.5.5:53', true),
      ('tls://223.5.5.5:853', true),
      ('https://8.8.8.8/dns-query', true),
      ('2001:db8::1', true),
      ('quic://[2001:db8::1]:853', true),
      ('system', true),
      ('tls://dns.google', false),
      ('https://dns.google/dns-query', false),
    ]) {
      expect(DnsServer.parse(text).isIp, isIp, reason: text);
    }
  });

  test('a policy key is taken apart and put back', () {
    for (final (key, type, content) in [
      ('+.example.com', RuleAction.DOMAIN_SUFFIX, 'example.com'),
      ('example.com', RuleAction.DOMAIN, 'example.com'),
      ('*.example.com', RuleAction.DOMAIN, '*.example.com'),
      ('geosite:cn,private', RuleAction.GEOSITE, 'cn,private'),
      ('rule-set:ads', RuleAction.RULE_SET, 'ads'),
      ('+.a.com,b.com', RuleAction.DOMAIN, '+.a.com,b.com'),
    ]) {
      expect(dnsMatcherOf(key), (type: type, content: content));
      expect(dnsMatcherKey(dnsMatcherOf(key)), key);
    }
    expect(dnsMatcherOf('Rule-Set:lan').type, RuleAction.RULE_SET);
  });

  test('every domain typed into one policy gets what the Core needs', () {
    for (final (type, typed, key) in [
      (
        RuleAction.DOMAIN_SUFFIX,
        'a.example, .b.example.,',
        '+.a.example,+.b.example',
      ),
      (RuleAction.DOMAIN, 'a.example. , *.b.example', 'a.example,*.b.example'),
      (RuleAction.GEOSITE, 'cn, private', 'geosite:cn,private'),
      (RuleAction.RULE_SET, ' my set ', 'rule-set:my set'),
      (RuleAction.DOMAIN_SUFFIX, ' , ', null),
    ]) {
      expect(typedDnsMatcherKey((type: type, content: typed)), key);
    }
    expect(dnsMatcherOf('+.a.example,+.b.example'), (
      type: RuleAction.DOMAIN_SUFFIX,
      content: 'a.example,b.example',
    ));
  });

  test('tells policy keys apart as the Core does', () {
    for (final (one, other, same) in [
      ('geosite:cn', 'GeoSite:CN', true),
      ('+.Example.com', '+.example.com', true),
      ('A.com', 'a.com', true),
      ('Rule-Set:lan', 'rule-set:lan', true),
      ('rule-set:lan', 'rule-set:LAN', false),
      ('geosite:cn', 'cn', false),
      ('+.a.com', 'a.com', false),
    ]) {
      expect(dnsKeyIdentity(one) == dnsKeyIdentity(other), same, reason: one);
    }
  });

  test('a bare IPv6 address is bracketed once something follows it', () {
    final bare = DnsServer.parse('2001:db8::1');
    expect(bare.text, '2001:db8::1');
    final out = bare.copyWith(exit: () => 'My Group');
    expect(out.text, '[2001:db8::1]#My%20Group');
    expect(
      out.copyWith(exit: () => null, params: ['ecs=1.2.3.0/24']).text,
      '[2001:db8::1]#ecs=1.2.3.0/24',
    );
    expect(
      DnsServer.parse(out.text).copyWith(exit: () => dnsDirect).text,
      '[2001:db8::1]#DIRECT',
    );
    expect(
      DnsServer.parse('1.1.1.1').copyWith(exit: () => dnsDirect).text,
      '1.1.1.1#DIRECT',
    );
  });

  test('a policy names its servers with any separator', () {
    expect(dnsServersOf('1.1.1.1'), ['1.1.1.1']);
    expect(dnsServersOf('1.1.1.1#A; 8.8.8.8, 9.9.9.9'), [
      '1.1.1.1#A',
      '8.8.8.8',
      '9.9.9.9',
    ]);
    expect(dnsServersOf(''), isEmpty);
  });
}
