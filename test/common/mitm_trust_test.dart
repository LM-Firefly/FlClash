import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/mitm_trust.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:system/system.dart';

const _pem = '''-----BEGIN CERTIFICATE-----
MIIBxjCCAW2gAwIBAgIUE7mKNCkR6iuATGzZPqCqjJNFbKswCgYIKoZIzj0EAwIw
MDEQMA4GA1UECgwHRmxDbGFzaDEcMBoGA1UEAwwTRmxDbGFzaCBDQSBURVNUMDAw
MTAgFw0yNjEwMjQxNjUzMTRaGA8yMTI2MDkzMDE2NTMxNFowMDEQMA4GA1UECgwH
RmxDbGFzaDEcMBoGA1UEAwwTRmxDbGFzaCBDQSBURVNUMDAwMTBZMBMGByqGSM49
AgEGCCqGSM49AwEHA0IABNn15sIzPbxvIn77jfHEL4v74KwWE39G7UhONuQavnNQ
Z8ozH+LJNXhfZ6E990ijPShyDUPcbGz8IUs0FkW46qWjYzBhMB0GA1UdDgQWBBTB
xMV0LGSPvHhH2n4Mg4I8o7ZSYjAfBgNVHSMEGDAWgBTBxMV0LGSPvHhH2n4Mg4I8
o7ZSYjAPBgNVHRMBAf8EBTADAQH/MA4GA1UdDwEB/wQEAwIBBjAKBggqhkjOPQQD
AgNHADBEAiBjQdoVkwyA4Zdcrh1gSvx2PDQO6AxrH90fxTt4ZvNEIAIgBg80krDn
billN9o10i2kxHN/yZkuSW4xpVUtd6kxP2s=
-----END CERTIFICATE-----
''';

final _ca = MitmCertificate(
  pem: _pem,
  fingerprint:
      '56:84:B9:9A:4C:8E:9C:B4:F3:63:94:25:A5:D2:B6:1C:'
      '2D:4B:05:C6:53:15:36:26:8B:AC:4A:2F:D7:37:8D:17',
  subject: 'FlClash CA TEST0001',
  notBefore: DateTime.utc(2026, 10, 24),
  notAfter: DateTime.utc(2126, 9, 30),
);

class _Certificates extends Fake implements AndroidCertificatesApi {
  _Certificates({
    bool user = false,
    bool system = false,
    bool root = true,
    String? fingerprint,
    this.asRoot = RootInstall.denied,
    this.forUser = UserInstall.saved,
    this.removed = true,
  }) : found = CaLocation(
         fingerprint: fingerprint ?? _ca.fingerprint,
         user: user,
         system: system,
         rootAvailable: root,
       );

  final CaLocation found;
  final RootInstall asRoot;
  final UserInstall forUser;
  final bool removed;
  final calls = <String>[];

  void _called(String call, Uint8List der) {
    expect(der, mitmCertificateDer(_ca));
    calls.add(call);
  }

  @override
  Future<CaLocation> locate(Uint8List der) async {
    expect(der, mitmCertificateDer(_ca));
    return found;
  }

  @override
  Future<RootInstall> installAsRoot(Uint8List der) async {
    _called('installAsRoot', der);
    return asRoot;
  }

  @override
  Future<UserInstall> installForUser(
    Uint8List der,
    String name,
    String fileName,
  ) async {
    _called('installForUser $name $fileName', der);
    return forUser;
  }

  @override
  Future<bool> removeAsRoot(Uint8List der) async {
    _called('removeAsRoot', der);
    return removed;
  }
}

void main() {
  Future<String> issueLeaf() async => 'leaf pem';
  final forUser = 'installForUser ${_ca.subject} ${mitmSavedFileName(_ca)}';

  group('Android', () {
    setUpAll(() => loadAppLocalizations(const Locale('en')));

    test('an installer that does not open fails the install', () async {
      final certificates = _Certificates(
        root: false,
        forUser: UserInstall.unavailable,
      );

      await expectLater(
        AndroidMitmTrustStore(certificates).install(_ca),
        throwsA(
          isA<MessageException>().having(
            (error) => error.message,
            'message',
            currentAppLocalizations.mitmSystemStoreFailed,
          ),
        ),
      );
      expect(certificates.calls, [forUser]);
    });

    test('a CA in the system store is trusted by every app', () async {
      final check = await AndroidMitmTrustStore(
        _Certificates(system: true),
      ).check(_ca, issueLeaf);

      expect(check.trust, MitmTrust.ready);
      expect(check.fingerprint, _ca.fingerprint);
      expect(check.systemStore, isTrue);
      expect(check.rootAvailable, isTrue);
    });

    test('the CA recorded is the one the device looked for', () async {
      final check = await AndroidMitmTrustStore(
        _Certificates(user: true, fingerprint: 'AB:CD'),
      ).check(_ca, issueLeaf);

      expect(check.fingerprint, 'AB:CD');
    });

    test('a CA in neither store names none to record', () async {
      final check = await AndroidMitmTrustStore(
        _Certificates(),
      ).check(_ca, issueLeaf);

      expect(check.trust, MitmTrust.notInstalled);
      expect(check.fingerprint, isNull);
    });

    test('su installs the CA before the user store is offered', () async {
      for (final (asRoot, outcome) in [
        (RootInstall.installed, MitmInstallOutcome.installed),
        (RootInstall.untilReboot, MitmInstallOutcome.untilReboot),
      ]) {
        final certificates = _Certificates(asRoot: asRoot);

        expect(await AndroidMitmTrustStore(certificates).install(_ca), outcome);
        expect(certificates.calls, ['installAsRoot']);
      }
    });

    test('a denied su falls back to the user store', () async {
      for (final (answer, outcome) in [
        (UserInstall.saved, MitmInstallOutcome.saved),
        (UserInstall.prompted, MitmInstallOutcome.prompted),
      ]) {
        final certificates = _Certificates(forUser: answer);

        expect(await AndroidMitmTrustStore(certificates).install(_ca), outcome);
        expect(certificates.calls, ['installAsRoot', forUser]);
      }
    });

    test('su takes the CA out of the system store', () async {
      final certificates = _Certificates(system: true);

      expect(
        await AndroidMitmTrustStore(certificates).remove(_ca),
        MitmRemoveOutcome.removed,
      );
      expect(certificates.calls, ['removeAsRoot']);
    });

    test('su is not asked where the system store lacks the CA', () async {
      for (final (user, outcome) in [
        (true, MitmRemoveOutcome.userStore),
        (false, MitmRemoveOutcome.removed),
      ]) {
        final certificates = _Certificates(user: user);

        expect(await AndroidMitmTrustStore(certificates).remove(_ca), outcome);
        expect(certificates.calls, isEmpty);
      }
    });

    test('a CA also in the user store is left for the user', () async {
      expect(
        await AndroidMitmTrustStore(
          _Certificates(user: true, system: true),
        ).remove(_ca),
        MitmRemoveOutcome.userStore,
      );
    });

    test('a system CA without su is left for the root manager', () async {
      expect(
        await AndroidMitmTrustStore(
          _Certificates(system: true, removed: false),
        ).remove(_ca),
        MitmRemoveOutcome.needsRoot,
      );
    });
  });
}
