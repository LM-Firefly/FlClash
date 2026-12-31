import 'dart:async';

import 'package:fl_clash/common/link.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late StreamController<Uri> links;
  late List<String> received;
  late List<String> modules;

  setUp(() {
    links = StreamController<Uri>.broadcast();
    received = [];
    modules = [];
    linkManager.uriLinkStream = () => links.stream;
  });

  tearDown(() async {
    linkManager.destroy();
    await links.close();
  });

  Future<void> listen() async {
    await linkManager.initAppLinksListen(received.add, modules.add);
  }

  Future<void> emit(String uri) async {
    links.add(Uri.parse(uri));
    await Future<void>.delayed(Duration.zero);
  }

  test('LinkManager is a singleton', () {
    expect(LinkManager(), same(linkManager));
  });

  test('an install-config link reports its url', () async {
    await listen();

    await emit('flclash://install-config?url=https://example.com/a.yaml');

    expect(received, ['https://example.com/a.yaml']);
    expect(modules, isEmpty);
  });

  test('an install-config link without a url is ignored', () async {
    await listen();

    await emit('flclash://install-config');

    expect(received, isEmpty);
  });

  test('an install-config link with a blank url is ignored', () async {
    await listen();

    await emit('flclash://install-config?url=');
    await emit('flclash://install-config?url=%20');

    expect(received, isEmpty);
  });

  test(
    'an install-config link with a share link delivers it for confirmation',
    () async {
      await listen();
      const share = 'ss://YWVzLTI1Ni1nY206cGFzcw@1.2.3.4:8388#node';

      await emit(
        'clash://install-config?url=${Uri.encodeQueryComponent(share)}',
      );
      await emit(
        'flclash://install-config?url=${Uri.encodeQueryComponent('vless://uuid@example.com:443#v')}',
      );

      expect(received, [share, 'vless://uuid@example.com:443#v']);
    },
  );

  test(
    'an install-config link with a non-http or control-char url is ignored',
    () async {
      await listen();

      await emit('flclash://install-config?url=file:///etc/passwd');
      await emit(
        'flclash://install-config?url=https://example.com/a.yaml%0Aevil',
      );
      await emit(
        'flclash://install-config?url=${Uri.encodeQueryComponent('ss://abc@1.2.3.4:443\x07#bad')}',
      );
      await emit(
        'flclash://install-config?url=${Uri.encodeQueryComponent('vless://a@b:443#\u202Ertl')}',
      );

      expect(received, isEmpty);
    },
  );

  test('a module link of every scheme and form reports its url', () async {
    await listen();
    const url = 'https://example.com/a.sgmodule?b=1&c=2';

    for (final scheme in protocolSchemes) {
      for (final action in ['install-module', 'install-override']) {
        await emit('$scheme://$action?url=${Uri.encodeQueryComponent(url)}');
      }
    }

    expect(modules, List.filled(6, url));
    expect(received, isEmpty);
  });

  test('a module link with an address it may not load is ignored', () async {
    await listen();

    for (final url in [
      '',
      'not-a-url',
      'file:///etc/passwd',
      'ftp://example.com/a.sgmodule',
      'ss://abc@1.2.3.4:443',
      'https://example.com/a\n',
      'https://example.com/\u202Ea',
      'https://example.com/\u200Ea',
    ]) {
      await emit(
        'flclash://install-module?url=${Uri.encodeQueryComponent(url)}',
      );
    }
    await emit('flclash://install-module');
    await emit('surge://install-module?url=https://example.com/a');

    expect(modules, isEmpty);
    expect(received, isEmpty);
  });

  test('a link for another host is ignored', () async {
    await listen();

    await emit('flclash://open-profile?url=https://example.com/a.yaml');

    expect(received, isEmpty);
  });

  test('listening again replaces the previous subscription', () async {
    await listen();
    final first = linkManager.subscription;

    await listen();

    expect(linkManager.subscription, isNot(same(first)));

    await emit('flclash://install-config?url=https://example.com/a.yaml');

    expect(received, ['https://example.com/a.yaml']);
  });

  test('a link with a scheme the app does not claim is ignored', () async {
    await listen();

    await emit('https://install-config?url=https://example.com/a.yaml');

    expect(received, isEmpty);
  });

  test('destroy stops delivery and is safe to repeat', () async {
    await listen();

    linkManager.destroy();
    linkManager.destroy();
    await emit('flclash://install-config?url=https://example.com/a.yaml');

    expect(linkManager.subscription, isNull);
    expect(received, isEmpty);
  });

  group('profileUrlFromQrCodes', () {
    test('accepts a bare url with surrounding whitespace', () {
      expect(
        profileUrlFromQrCodes([' https://example.com/sub?token=1\n']),
        'https://example.com/sub?token=1',
      );
    });

    test('unwraps the url of an install-config link for every scheme', () {
      for (final scheme in ['clash', 'clashmeta', 'flclash']) {
        expect(
          profileUrlFromQrCodes([
            '$scheme://install-config?url=https%3A%2F%2Fexample.com%2Fa.yaml',
          ]),
          'https://example.com/a.yaml',
        );
      }
    });

    test('rejects codes that carry no profile url', () {
      expect(
        profileUrlFromQrCodes([
          null,
          '',
          'plain text',
          'https://',
          'clash://install-config?url=not-a-url',
          'clash://open-profile?url=https://example.com/a.yaml',
          'other://install-config?url=https://example.com/a.yaml',
        ]),
        isNull,
      );
    });

    test('accepts a proxy share link', () {
      expect(
        profileUrlFromQrCodes([
          'plain text',
          'vmess://eyJhZGQiOiIxLjIuMy40In0=',
        ]),
        'vmess://eyJhZGQiOiIxLjIuMy40In0=',
      );
      expect(
        profileUrlFromQrCodes([
          'clash://install-config?url=${Uri.encodeQueryComponent('ss://abc@1.2.3.4:443#n')}',
        ]),
        'ss://abc@1.2.3.4:443#n',
      );
    });

    test('returns the first code that carries a profile url', () {
      expect(
        profileUrlFromQrCodes([
          'plain text',
          'flclash://install-config?url=https://example.com/first.yaml',
          'https://example.com/second.yaml',
        ]),
        'https://example.com/first.yaml',
      );
    });
  });
}
