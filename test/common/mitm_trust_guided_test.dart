import 'dart:convert';
import 'dart:io';

import 'package:collection/collection.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/mitm_trust.dart';
import 'package:fl_clash/common/mitm_trust_guided.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:system/system.dart';
import 'package:xml/xml.dart';

const _der = [1, 2, 3, 4];

String _pemOf(List<int> der) =>
    '-----BEGIN CERTIFICATE-----\n${base64.encode(der)}\n'
    '-----END CERTIFICATE-----\n';

final _ca = MitmCertificate(
  pem: _pemOf(_der),
  fingerprint: 'AB:CD',
  subject: 'FlClash CA TEST0001',
  notBefore: DateTime.utc(2026),
  notAfter: DateTime.utc(2036),
);

typedef _Answer = ({int status, String? type, List<int> body});

Future<_Answer> _get(String url) => HttpOverrides.runZoned(() async {
  final client = HttpClient();
  try {
    final response = await (await client.getUrl(Uri.parse(url))).close();
    return (
      status: response.statusCode,
      type: response.headers.contentType?.mimeType,
      body: [for (final chunk in await response.toList()) ...chunk],
    );
  } finally {
    client.close(force: true);
  }
}, createHttpClient: (context) => _RealOverrides().createHttpClient(context));

class _RealOverrides extends HttpOverrides {}

Map<String, XmlElement> _dictOf(XmlElement dict) => {
  for (final [key, value] in dict.childElements.slices(2)) key.innerText: value,
};

class _Ios extends Fake implements IosCertificatesApi {
  _Ios({this.root, this.onPage});

  final String? root;
  final Future<void> Function(String url)? onPage;
  final asked = <(List<Uint8List>, String)>[];

  @override
  Future<String?> trustedRoot(List<Uint8List> chain, String host) async {
    asked.add((chain, host));
    return root;
  }

  @override
  Future<void> showPage(String url) => onPage!(url);

  var settings = 0;

  @override
  Future<void> openSettings() async => settings++;
}

class _Ohos extends Fake implements OhosCertificatesApi {
  _Ohos({this.state = 'absent', this.failure});

  final String state;
  final PlatformException? failure;
  final calls = <String>[];

  @override
  Future<String> stateOf(String fingerprint) async {
    calls.add(fingerprint);
    return state;
  }

  @override
  Future<void> openInstallPage() => _open('openInstallPage');

  @override
  Future<void> openTrustedPage() => _open('openTrustedPage');

  Future<void> _open(String page) async {
    calls.add(page);
    if (failure case final failure?) {
      throw failure;
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Matcher says(String text) => throwsA(
    isA<MessageException>().having((error) => '$error', 'text', contains(text)),
  );

  group('iOS', () {
    test('asks the system about a leaf the CA signed', () async {
      for (final (root, trust) in [
        ('EF:01', MitmTrust.ready),
        (null, MitmTrust.untrusted),
      ]) {
        final certificates = _Ios(root: root);
        final check = await IosMitmTrustStore(
          certificates,
        ).check(_ca, () async => _pemOf([9, 8]));

        expect(check.trust, trust);
        expect(check.fingerprint, root);
        final (chain, host) = certificates.asked.single;
        expect(host, mitmCheckHost);
        expect(chain, [
          [9, 8],
          _der,
        ]);
      }
    });

    test('serves the profile over loopback until the page is closed', () async {
      late Uri url;
      final answers = <_Answer>[];
      final certificates = _Ios(
        onPage: (page) async {
          url = Uri.parse(page);
          for (final part in ['/ca.key', url.path, url.path]) {
            answers.add(await _get('${url.resolve(part)}'));
          }
        },
      );

      expect(
        await IosMitmTrustStore(certificates).install(_ca),
        MitmInstallOutcome.prompted,
      );

      expect(url.host, '127.0.0.1');
      final [other, first, again] = answers;
      expect(other.status, HttpStatus.notFound);
      expect(first.type, 'application/x-apple-aspen-config');
      expect(utf8.decode(first.body), contains(_ca.subject));
      expect(again.body, first.body);
      await expectLater(_get('$url'), throwsA(isA<SocketException>()));
    });

    test('a page closed before it took the profile says so', () async {
      late String url;
      final certificates = _Ios(onPage: (page) async => url = page);

      await expectLater(
        IosMitmTrustStore(certificates).install(_ca),
        says(currentAppLocalizations.mitmIosDownloadFailed),
      );
      await expectLater(_get(url), throwsA(isA<SocketException>()));
    });

    test('the steps left after the download lead into Settings', () async {
      final certificates = _Ios();
      final store = IosMitmTrustStore(certificates);
      final texts = currentAppLocalizations;

      expect(store.installSteps(texts, _ca), texts.mitmIosInstallSteps);
      expect(
        store.remainingSteps(texts, _ca),
        texts.mitmIosRemainingSteps(_ca.subject),
      );
      final next = store.followUp(texts, _ca);
      expect(next.message, startsWith(store.remainingSteps(texts, _ca)));
      expect(next.message, endsWith(texts.mitmIosSettingsBackNote));
      await next.openSettings();
      expect(certificates.settings, 1);
      expect(store.untrustedLabel(texts), texts.mitmCertificateUntrusted);
    });

    test('the profile holds the CA alone, under a lasting identity', () async {
      Future<Map<String, XmlElement>> profileOf(MitmCertificate ca) async {
        late String profile;
        final certificates = _Ios(
          onPage: (page) async =>
              profile = utf8.decode((await _get(page)).body),
        );
        await IosMitmTrustStore(certificates).install(ca);
        return _dictOf(
          XmlDocument.parse(profile).rootElement.childElements.single,
        );
      }

      final outer = await profileOf(_ca.copyWith(subject: 'A <&> B'));
      final inner = _dictOf(outer['PayloadContent']!.childElements.single);

      expect(outer['PayloadType']!.innerText, 'Configuration');
      expect(outer['PayloadDisplayName']!.innerText, 'A <&> B');
      expect(inner['PayloadType']!.innerText, 'com.apple.security.root');
      expect(base64.decode(inner['PayloadContent']!.innerText), _der);

      final next = await profileOf(_ca.copyWith(pem: _pemOf([5, 6])));
      String id(Map<String, XmlElement> dict, String key) =>
          dict['Payload$key']!.innerText;
      expect(id(next, 'Identifier'), id(outer, 'Identifier'));
      expect(
        {id(outer, 'UUID'), id(inner, 'UUID'), id(next, 'UUID')},
        allOf(
          hasLength(3),
          everyElement(
            matches(RegExp(r'^[0-9A-F]{8}(-[0-9A-F]{4}){3}-[0-9A-F]{12}$')),
          ),
        ),
      );
    });
  });

  group('HarmonyOS', () {
    test('reads what the system holds under the fingerprint', () async {
      for (final (state, trust) in [
        ('trusted', MitmTrust.ready),
        ('disabled', MitmTrust.untrusted),
        ('absent', MitmTrust.notInstalled),
      ]) {
        final certificates = _Ohos(state: state);
        final check = await OhosMitmTrustStore(
          certificates,
        ).check(_ca, () => throw StateError('no leaf is needed'));

        expect(check.trust, trust);
        expect(
          check.fingerprint,
          trust == MitmTrust.ready ? _ca.fingerprint : isNull,
        );
        expect(certificates.calls, [_ca.fingerprint]);
      }
    });

    test('opens the install page once the file is saved', () async {
      final certificates = _Ohos();
      final saved = <String, String>{};
      Future<Uri?> save(String name, Uint8List bytes) async {
        expect(certificates.calls, isEmpty);
        saved[name] = utf8.decode(bytes);
        return Uri.file('/$name');
      }

      await OhosMitmTrustStore(certificates, save: save).install(_ca);
      expect(saved, {mitmSavedFileName(_ca): _ca.pem});
      expect(certificates.calls, ['openInstallPage']);

      final left = _Ohos();
      await OhosMitmTrustStore(left, save: (_, _) async => null).install(_ca);
      expect(left.calls, isEmpty);
    });

    test('a page that does not open tells what to look for', () async {
      final store = OhosMitmTrustStore(
        _Ohos(failure: PlatformException(code: '29700004')),
        save: (_, _) async => Uri.file('/a'),
      );

      await expectLater(store.install(_ca), says(mitmSavedFileName(_ca)));
      await expectLater(
        store.openRemovePage(_ca)!(),
        says(currentAppLocalizations.mitmOhosRemovePageFailed(_ca.subject)),
      );
    });
  });
}
