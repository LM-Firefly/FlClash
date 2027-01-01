import 'package:code_forge/code_forge.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/editor/editor.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/concord_config.dart';

CodeForgeCompletion? _complete(
  String document, {
  Language language = Language.yaml,
  EditorSchema schema = EditorSchema.config,
  Set<String> words = const {},
}) {
  final caret = document.indexOf('|');
  final text = document.replaceFirst('|', '');
  final lines = text.substring(0, caret).split('\n');
  final line = lines.length - 1;
  return editorCompletionSource(language, schema)!(
    CodeForgeCompletionRequest(
      lines: text.split('\n'),
      version: 1,
      line: line,
      lineText: text.split('\n')[line],
      column: lines.last.length,
      documentWords: words,
    ),
  );
}

List<String> _labels(CodeForgeCompletion? completion) => [
  for (final suggestion in completion?.suggestions ?? const [])
    suggestion.label,
];

String? _inserted(CodeForgeCompletion? completion, String label) => completion!
    .suggestions
    .firstWhere((suggestion) => suggestion.label == label)
    .snippet
    ?.body;

const _profile = '''
proxies:
  - name: node-a
    type: vmess
  - {name: node-b, type: trojan}
proxy-groups:
  - name: Proxy
    type: select
    proxies:
      - node-a
rule-providers:
  ads:
    type: http
''';

void main() {
  group('Clash YAML', () {
    test('completes every rule type the core reads, with its options', () {
      for (final type in concordSupportedKeys('rule-types')) {
        expect(_labels(_complete('rules:\n  - $type|')), contains(type));
        if (const {'MATCH', 'AND', 'OR', 'NOT', 'SUB-RULE'}.contains(type)) {
          continue;
        }
        expect(
          _labels(_complete('rules:\n  - $type,a,DIR|')),
          contains('DIRECT'),
          reason: type,
        );
        expect(
          _labels(_complete('rules:\n  - $type,a,DIRECT,no-|')),
          RuleAction.of(type)!.hasParams ? ['no-resolve'] : isEmpty,
          reason: type,
        );
      }
    });

    test('completes top-level keys and inserts the separator', () {
      final completion = _complete('mode: rule\nmix|');
      expect(_labels(completion).first, 'mixed-port');
      expect(_inserted(completion, 'mixed-port'), 'mixed-port: ');
    });

    test(
      'omits disabled controllers and offers the listeners Concord serves',
      () {
        final controllers = _labels(_complete('external-controller-|'));
        expect(controllers, isNot(contains('external-controller-tls')));
        expect(controllers, isNot(contains('external-controller-unix')));
        expect(controllers, isNot(contains('external-controller-pipe')));
        expect(_labels(_complete('listen|')), contains('listeners'));
      },
    );

    test('keeps dashes in the prefix and opens a sequence', () {
      final completion = _complete('proxy-g|');
      expect(completion!.prefix, 'proxy-g');
      expect(_labels(completion), ['proxy-groups']);
      expect(_inserted(completion, 'proxy-groups'), 'proxy-groups:\n\t- ');
    });

    test('offers the keys of the enclosing map it does not have yet', () {
      final labels = _labels(_complete('dns:\n  enable: true\n  en|'));
      expect(labels, contains('enhanced-mode'));
      expect(labels, isNot(contains('enable')));
    });

    test('reads through a comment after a parent key', () {
      final labels = _labels(
        _complete('dns: # resolver\n  enable: true\n  en|'),
      );
      expect(labels, contains('enhanced-mode'));
    });

    test('completes a value from its key', () {
      expect(_labels(_complete('mode: g|')), ['global']);
      expect(_labels(_complete('dns:\n  enhanced-mode: fa|')), ['fake-ip']);
    });

    test('offers the fields of the proxy type', () {
      const vmess = 'proxies:\n  - name: a\n    type: vmess\n    alt|';
      expect(_labels(_complete(vmess)), contains('alterId'));
      const ss = 'proxies:\n  - name: a\n    type: ss\n    alt|';
      expect(_labels(_complete(ss)), isNot(contains('alterId')));
      expect(
        _labels(_complete('proxies:\n  - name: a\n    type: ss\n    ci|')),
        contains('cipher'),
      );
      const direct = 'proxies:\n  - name: a\n    type: direct\n    ser|';
      expect(_labels(_complete(direct)), isNot(contains('server')));
    });

    test('completes the dns and rematch outbounds and ShadowTLS', () {
      expect(
        _labels(_complete('proxies:\n  - name: a\n    type: rem|')),
        contains('rematch'),
      );
      expect(
        _labels(_complete('proxies:\n  - name: a\n    type: dn|')),
        contains('dns'),
      );
      const rematch = 'proxies:\n  - name: a\n    type: rematch\n    target|';
      expect(
        _labels(_complete(rematch)),
        containsAll(['target-rematch-name', 'target-sub-rule']),
      );
      const trojan = 'proxies:\n  - name: a\n    type: trojan\n    shadow|';
      expect(_labels(_complete(trojan)), contains('shadow-tls-opts'));
      expect(
        _labels(_complete('rules:\n  - REMATCH|')),
        contains('REMATCH-NAME'),
      );
    });

    test('completes every ShadowTLS option Concord reads', () {
      const opts =
          'proxies:\n  - name: a\n    type: trojan\n    shadow-tls-opts:\n';
      for (final key in [
        'host',
        'password',
        'version',
        'fingerprint',
        'skip-cert-verify',
        'alpn',
        'certificate',
        'private-key',
        'name-cert-verify',
      ]) {
        final typed = key.substring(0, 3);
        expect(_labels(_complete('$opts      $typed|')), contains(key));
      }
    });

    test('completes Snell v6, JLS, gost-plugin and gost-relay', () {
      const proxy = 'proxies:\n  - name: a\n';
      expect(
        _labels(_complete('$proxy    type: gost-r|')),
        contains('gost-relay'),
      );
      expect(
        _labels(_complete('$proxy    type: gost-relay\n    forw|')),
        contains('forward'),
      );
      expect(
        _labels(_complete('$proxy    type: snell\n    userk|')),
        contains('userkey'),
      );
      const obfs = '$proxy    type: snell\n    obfs-opts:\n      mode: j|';
      expect(_labels(_complete(obfs)), contains('jls'));
      expect(
        _labels(_complete('$proxy    type: trojan\n    jls|')),
        contains('jls-opts'),
      );
      const ss = '$proxy    type: ss\n';
      expect(_labels(_complete('$ss    plugin: g|')), contains('gost-plugin'));
      expect(_labels(_complete('$ss    plugin: j|')), contains('jls'));
      expect(
        _labels(_complete('$ss    plugin-opts:\n      userna|')),
        contains('username'),
      );
    });

    test('completes MASQUE and the fields Concord reads for it', () {
      const proxy = 'proxies:\n  - name: a\n';
      expect(_labels(_complete('$proxy    type: masq|')), contains('masque'));
      const masque = '$proxy    type: masque\n';
      for (final key in ['public-key', 'ipv6', 'uri', 'network', 'mtu']) {
        final typed = key.substring(0, 3);
        expect(_labels(_complete('$masque    $typed|')), contains(key));
      }
      expect(
        _labels(_complete('$masque    network: h|')),
        unorderedEquals(['h3', 'h2', 'h3-l4proxy']),
      );
      expect(
        _labels(_complete('$masque    name-|')),
        isNot(contains('name-cert-verify')),
      );
    });

    test('completes what a MASQUE node reads under connect-ip', () {
      const masque = 'proxies:\n  - name: a\n    type: masque\n';
      expect(_labels(_complete('$masque    protocol: c|')), ['connect-ip']);
      const standard = '$masque    protocol: connect-ip\n';
      for (final key in ['username', 'path', 'headers', 'certificate']) {
        final typed = key.substring(0, 3);
        expect(_labels(_complete('$standard    $typed|')), contains(key));
      }
      expect(
        _labels(_complete('$standard    publ|')),
        isNot(contains('public-key')),
      );
      expect(
        _labels(_complete('$standard    network: h|')),
        unorderedEquals(['h3', 'h2', 'h1']),
      );
    });

    test('completes a MASQUE listener', () {
      const listener = 'listeners:\n  - name: a\n';
      expect(
        _labels(_complete('$listener    type: masq|')),
        contains('masque'),
      );
      const masque = '$listener    type: masque\n';
      expect(
        _labels(_complete('$masque    adv|')),
        contains('advertise-routes'),
      );
      expect(
        _labels(_complete('$masque    network:\n      - h|')),
        unorderedEquals(['h3', 'h2', 'h1']),
      );
    });

    test('completes a nested value by the type of the map that holds it', () {
      List<String> network(String head, String typed, [String tail = '']) =>
          _labels(_complete('$head    network:\n      $typed|\n$tail'));

      const versions = ['h3', 'h2', 'h1'];
      String listener(String type) => '  - name: $type\n    type: $type\n';
      final others = [
        for (final type in ['tunnel', 'naive', 'masque', 'trusttunnel'])
          listener(type),
      ].join();
      for (final type in ['tunnel', 'naive', 'trusttunnel']) {
        final head = 'listeners:\n$others${listener(type)}';
        expect(network(head, '- t', others), ['tcp'], reason: type);
        expect(network(head, '- u', others), ['udp'], reason: type);
        expect(network(head, '- h', others), isEmpty, reason: type);
      }
      final masque = 'listeners:\n$others${listener('masque')}';
      expect(network(masque, '- h', others), unorderedEquals(versions));
      expect(network(masque, '- t', others), isEmpty);
      expect(
        network('listeners:\n  - name: a\n', '- t', '    type: tunnel\n'),
        ['tcp'],
        reason: 'the type may follow',
      );

      const node = 'proxies:\n  - name: a\n    type: masque\n';
      expect(network(node, 'h'), unorderedEquals(['h3', 'h2', 'h3-l4proxy']));
      expect(
        network('$node    protocol: connect-ip\n', 'h'),
        unorderedEquals(versions),
      );
    });

    test('completes the keys of an item the caret line opens', () {
      final completion = _complete('proxies:\n  - na|');
      expect(_labels(completion).first, 'name');
      const nested = 'proxy-groups:\n  - name: G\n    type: select\n  - pro|';
      expect(_inserted(_complete(nested), 'proxies'), 'proxies:\n  \t- ');
    });

    test('completes the protocol a client came in by', () {
      expect(_labels(_complete('rules:\n  - IN-TYPE,MAS|')), ['MASQUE']);
      expect(_labels(_complete('rules:\n  - IN-TYPE,NAI|')), ['NAIVE']);
    });

    test('completes rule types, matching segments and abbreviations', () {
      expect(
        _labels(_complete('rules:\n  - DOMAIN-S|')).first,
        'DOMAIN-SUFFIX',
      );
      expect(
        _labels(_complete('rules:\n  - suffix|')),
        contains('DOMAIN-SUFFIX'),
      );
      final completion = _complete('rules:\n- dsuf|');
      expect(_labels(completion).first, 'DOMAIN-SUFFIX');
      expect(_inserted(completion, 'DOMAIN-SUFFIX'), 'DOMAIN-SUFFIX,');
    });

    test('completes rule payloads, policies and options', () {
      const rules = '${_profile}rules:\n';
      expect(
        _labels(_complete('$rules  - GEOSITE,geolocation|')),
        unorderedEquals(['geolocation-!cn', 'geolocation-cn']),
      );
      expect(_labels(_complete('$rules  - RULE-SET,a|')), ['ads']);
      final policy = _complete('$rules  - DOMAIN,example.com,Pr|');
      expect(_labels(policy).first, 'Proxy');
      expect(policy!.suggestions.first.detail, 'select');
      expect(_labels(_complete('$rules  - MATCH,DI|')), ['DIRECT']);
      expect(_labels(_complete('$rules  - MATCH,GL|')), ['GLOBAL']);
      expect(_labels(_complete('$rules  - MATCH,COM|')), ['COMPATIBLE']);
      expect(_labels(_complete('$rules  - GEOIP,CN,DIRECT,no|')), [
        'no-resolve',
      ]);
      expect(_labels(_complete('$rules  - AND,((DOMAIN,a),(NET|')), [
        'NETWORK',
      ]);
      expect(
        _labels(_complete('$rules  - AND,((DOMAIN,a),(NETWORK,udp)),node|')),
        ['node-a', 'node-b'],
      );
    });

    test('keeps the names across edits outside the sections holding them', () {
      final source = editorCompletionSource(
        Language.yaml,
        EditorSchema.config,
      )!;
      List<String> policies(
        String profile,
        int version,
        ({int line, int removed, int inserted})? edited, {
        String rules = '  - MATCH,no',
      }) {
        final lines = '${profile}rules:\n$rules'.split('\n');
        return _labels(
          source(
            CodeForgeCompletionRequest(
              lines: lines,
              version: version,
              line: lines.length - 1,
              lineText: lines.last,
              column: lines.last.length,
              linesEditedSince: (_) => edited,
            ),
          ),
        );
      }

      final renamed = _profile.replaceFirst('node-a', 'node-z');
      expect(policies(_profile, 1, null), contains('node-a'));
      expect(
        policies(renamed, 2, (line: 13, removed: 0, inserted: 0)),
        contains('node-a'),
      );
      expect(
        policies(renamed, 3, (line: 1, removed: 0, inserted: 0)),
        contains('node-z'),
      );
      expect(
        policies(_profile, 4, (line: 12, removed: 0, inserted: 0)),
        contains('node-a'),
      );
      expect(
        policies(renamed, 5, (
          line: 13,
          removed: 0,
          inserted: 1,
        ), rules: '  - DOMAIN,a,DIRECT\n  - MATCH,no'),
        contains('node-a'),
      );
    });

    test('completes group members from the names the profile defines', () {
      final completion = _complete(
        _profile.replaceFirst(
          '      - node-a\n',
          '      - node-a\n      - node|\n',
        ),
      );
      expect(_labels(completion), ['node-a', 'node-b']);
      expect(completion!.suggestions.last.detail, 'trojan');
    });

    test('completes a flow sequence member', () {
      const document =
          'proxy-groups:\n  - name: G\n    type: select\n'
          '    proxies: [DIRECT, REJ|';
      expect(_labels(_complete(document)), ['REJECT', 'REJECT-DROP']);
      expect(
        _labels(_complete(document.replaceFirst('REJ|', 'GL|'))),
        isNot(contains('GLOBAL')),
      );
    });

    test('completes against the part of the config being edited', () {
      expect(
        _labels(
          _complete('enable: true\nnameserver-p|', schema: EditorSchema.dns),
        ).first,
        'nameserver-policy',
      );
      expect(
        _labels(
          _complete(
            'nameserver:\n  - https://dns.al|',
            schema: EditorSchema.dns,
          ),
        ),
        ['https://dns.alidns.com/dns-query'],
      );
      expect(
        _labels(
          _complete('name: a\ntype: vless\nfl|', schema: EditorSchema.proxy),
        ),
        ['flow'],
      );
    });

    test('falls back to document words where the schema has no keys', () {
      final completion = _complete(
        'hosts:\n  exa|',
        words: {'example', 'other'},
      );
      expect(_labels(completion), ['example']);
    });

    test('stays quiet in comments', () {
      expect(_complete('# mix|'), isNull);
      expect(_complete('mode: rule # gl|'), isNull);
      expect(_complete("mode: 'rule' # gl|"), isNull);
    });

    test('completes a name with a number sign inside quotes', () {
      final completion = _complete('''
proxies:
  - name: 'JP #1'
    type: vmess
  - name: relay
    dialer-proxy: 'JP #|
''');
      expect(completion!.prefix, 'JP #');
      expect(_labels(completion), contains('JP #1'));
    });
  });

  group('script', () {
    CodeForgeCompletion? script(
      String document, {
      Set<String> words = const {},
    }) => _complete(document, language: Language.javaScript, words: words);

    test('completes config members, bracketing the dashed ones', () {
      final completion = script('const main = (config) => {\n  config.prox|');
      expect(completion!.prefix, '.prox');
      expect(_labels(completion), containsAll(['proxies', 'proxy-groups']));
      expect(_inserted(completion, 'proxy-groups'), "['proxy-groups']");
      expect(_inserted(completion, 'proxies'), '.proxies');
      expect(_labels(script("config['proxy-p|")).first, 'proxy-providers');
    });

    test('completes known values inside a string', () {
      expect(_labels(script("({ type: 'vm|")), ['vmess']);
      expect(
        _labels(script("p.type === 'hyst|")),
        unorderedEquals(['hysteria2', 'hysteria', 'hysteria2-realm']),
      );
      expect(
        _labels(script("proxy.type === 'hyst|")),
        unorderedEquals(['hysteria2', 'hysteria']),
      );
      expect(
        _labels(script("proxy?.type === 'hyst|")),
        unorderedEquals(['hysteria2', 'hysteria']),
      );
      expect(
        _labels(script("proxy?.['type'] === 'hyst|")),
        unorderedEquals(['hysteria2', 'hysteria']),
      );
      expect(
        _labels(script("listener.type === 'hyst|")),
        unorderedEquals(['hysteria2', 'hysteria2-realm']),
      );
      expect(
        _labels(script("group.type === 's|")),
        unorderedEquals(['select', 'smart']),
      );
      expect(_labels(script("group.type === 'hyst|")), isEmpty);
      expect(_labels(script("proxyProvider.type === 'ht|")), ['http']);
      expect(_labels(script("proxyProvider.type === 'vm|")), isEmpty);
      expect(_labels(script("config.mode === 'h|")), isEmpty);
      expect(_labels(script("config.mode === 'a|")), isEmpty);
      expect(
        _labels(script("config.proxies[0].type === 'hyst|")),
        unorderedEquals(['hysteria2', 'hysteria']),
      );
      expect(
        _labels(script("config.proxies?.[0]?.type === 'hyst|")),
        unorderedEquals(['hysteria2', 'hysteria']),
      );
      expect(
        _labels(script("proxy['type'] === 'hyst|")),
        unorderedEquals(['hysteria2', 'hysteria']),
      );
    });

    test('completes methods with their parentheses', () {
      final completion = script('config.proxies.fil|');
      expect(_labels(completion).first, 'filter');
      expect(_inserted(completion, 'filter'), r'filter($0)');
    });

    test('completes object keys only inside an object literal', () {
      final object = script('proxies.push({\n  name: "a",\n  skip|');
      expect(_labels(object), ['skip-cert-verify']);
      expect(_inserted(object, 'skip-cert-verify'), "'skip-cert-verify': ");
      final block = script('if (ok) {\n  ret|');
      expect(_labels(block), ['return']);
    });

    test('completes keywords, globals and document words', () {
      expect(
        _labels(script('con|', words: {'connections'})),
        unorderedEquals([
          'const',
          'config',
          'console',
          'continue',
          'connections',
        ]),
      );
      expect(script("const a = 'con|"), isNull);
      expect(script('// con|'), isNull);
    });
  });
}
