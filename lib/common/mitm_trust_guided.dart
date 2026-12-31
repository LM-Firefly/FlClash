import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter/services.dart';
import 'package:system/system.dart';

import 'app_localizations.dart';
import 'constant.dart';
import 'exception.dart';
import 'mitm_trust.dart';
import 'picker.dart';
import 'print.dart';

/// A store that only the user can change, in the system's settings.
abstract class GuidedMitmTrustStore implements AppMitmTrustStore {
  const GuidedMitmTrustStore();

  String installSteps(AppLocalizations appLocalizations, MitmCertificate ca);

  String remainingSteps(
    AppLocalizations appLocalizations,
    MitmCertificate ca,
  ) => installSteps(appLocalizations, ca);

  ({String message, Future<void> Function() openSettings})? followUp(
    AppLocalizations appLocalizations,
    MitmCertificate ca,
  ) => null;

  String untrustedLabel(AppLocalizations appLocalizations) =>
      appLocalizations.mitmTrustUntrusted;

  String removeSteps(AppLocalizations appLocalizations, MitmCertificate ca);

  /// Opens the page [removeSteps] names, null where the system lets no app.
  Future<void> Function()? openRemovePage(MitmCertificate ca);

  @override
  Future<MitmRemoveOutcome> remove(MitmCertificate ca) async =>
      MitmRemoveOutcome.userStore;
}

/// The CA as iOS installs it. The fixed identifier lets a new CA replace the profile of the old one.
String _profileOf(MitmCertificate ca) {
  final der = mitmCertificateDer(ca);
  final name = const HtmlEscape(HtmlEscapeMode.element).convert(ca.subject);
  String payload(String type, String identifier, String content) =>
      '''
<dict>
<key>PayloadType</key><string>$type</string>
<key>PayloadVersion</key><integer>1</integer>
<key>PayloadIdentifier</key><string>$identifier</string>
<key>PayloadUUID</key><string>${_uuidOf([...utf8.encode(identifier), ...der])}</string>
<key>PayloadDisplayName</key><string>$name</string>
<key>PayloadContent</key>$content
</dict>''';
  final certificate = payload(
    'com.apple.security.root',
    '$packageName.mitm.certificate',
    '<data>${base64.encode(der)}</data>',
  );
  return '''
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
${payload('Configuration', '$packageName.mitm', '<array>$certificate</array>')}
</plist>
''';
}

String _uuidOf(List<int> content) => '${md5.convert(content)}'
    .replaceFirstMapped(
      RegExp(r'^(.{8})(.{4})(.{4})(.{4})'),
      (match) => '${match[1]}-${match[2]}-${match[3]}-${match[4]}-',
    )
    .toUpperCase();

class IosMitmTrustStore extends GuidedMitmTrustStore {
  const IosMitmTrustStore(this._certificates);

  final IosCertificatesApi _certificates;

  /// iOS tells whether a chain is trusted, not whether the CA is installed.
  @override
  Future<MitmTrustCheck> check(
    MitmCertificate ca,
    Future<String> Function() issueLeaf,
  ) async {
    final root = await _certificates.trustedRoot([
      pemDer(await issueLeaf()),
      mitmCertificateDer(ca),
    ], mitmCheckHost);
    return root == null
        ? const MitmTrustCheck.untrusted()
        : MitmTrustCheck.ready(root);
  }

  /// Only Safari hands a profile to Settings, so its page in the app downloads
  /// this one from the app, which serves it until the page is closed.
  @override
  Future<MitmInstallOutcome> install(MitmCertificate ca) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    try {
      final profile = utf8.encode(_profileOf(ca));
      var served = false;
      server.listen((request) async {
        final response = request.response;
        if (request.method != 'GET' || request.uri.path != _profilePath) {
          response.statusCode = HttpStatus.notFound;
          await response.close();
          return;
        }
        response
          ..headers.contentType = ContentType(
            'application',
            'x-apple-aspen-config',
          )
          ..contentLength = profile.length
          ..add(profile);
        await response.close();
        served = true;
      }, onError: _logFailure);
      await _certificates.showPage(
        'http://${server.address.address}:${server.port}$_profilePath',
      );
      if (served) {
        return MitmInstallOutcome.prompted;
      }
    } finally {
      await server.close(force: true);
    }
    throw MessageException(currentAppLocalizations.mitmIosDownloadFailed);
  }

  static void _logFailure(Object error) => commonPrint.log(
    'Serving the certificate profile failed: $error',
    logLevel: LogLevel.warning,
  );

  static const _profilePath = '/FlClash-CA.mobileconfig';

  @override
  String installSteps(AppLocalizations appLocalizations, MitmCertificate ca) =>
      appLocalizations.mitmIosInstallSteps;

  @override
  String remainingSteps(
    AppLocalizations appLocalizations,
    MitmCertificate ca,
  ) => appLocalizations.mitmIosRemainingSteps(ca.subject);

  @override
  ({String message, Future<void> Function() openSettings}) followUp(
    AppLocalizations appLocalizations,
    MitmCertificate ca,
  ) => (
    message:
        '${remainingSteps(appLocalizations, ca)}\n\n'
        '${appLocalizations.mitmIosSettingsBackNote}',
    openSettings: _certificates.openSettings,
  );

  /// iOS does not tell a CA that is not installed from one that is not trusted.
  @override
  String untrustedLabel(AppLocalizations appLocalizations) =>
      appLocalizations.mitmCertificateUntrusted;

  @override
  String removeSteps(AppLocalizations appLocalizations, MitmCertificate ca) =>
      appLocalizations.mitmIosRemoveSteps(ca.subject);

  @override
  Future<void> Function()? openRemovePage(MitmCertificate ca) => null;
}

class OhosMitmTrustStore extends GuidedMitmTrustStore {
  const OhosMitmTrustStore(this._certificates, {this.save = _saveFile});

  final OhosCertificatesApi _certificates;

  final Future<Uri?> Function(String fileName, Uint8List bytes) save;

  static Future<Uri?> _saveFile(String fileName, Uint8List bytes) =>
      picker.saveFile(fileName, bytes);

  @override
  Future<MitmTrustCheck> check(
    MitmCertificate ca,
    Future<String> Function() issueLeaf,
  ) async {
    return switch (await _certificates.stateOf(ca.fingerprint)) {
      'trusted' => MitmTrustCheck.ready(ca.fingerprint),
      'disabled' => const MitmTrustCheck.untrusted(),
      _ => const MitmTrustCheck.notInstalled(),
    };
  }

  /// The system's page takes the certificate from a file the user picks.
  @override
  Future<MitmInstallOutcome> install(MitmCertificate ca) async {
    if (await save(mitmSavedFileName(ca), utf8.encode(ca.pem)) != null) {
      await _openPage(
        _certificates.openInstallPage,
        currentAppLocalizations.mitmOhosPageFailed(mitmSavedFileName(ca)),
      );
    }
    return MitmInstallOutcome.prompted;
  }

  @override
  String installSteps(AppLocalizations appLocalizations, MitmCertificate ca) =>
      appLocalizations.mitmOhosInstallSteps(mitmSavedFileName(ca));

  @override
  String removeSteps(AppLocalizations appLocalizations, MitmCertificate ca) =>
      appLocalizations.mitmOhosRemoveSteps(ca.subject);

  @override
  Future<void> Function()? openRemovePage(MitmCertificate ca) =>
      () => _openPage(
        _certificates.openTrustedPage,
        currentAppLocalizations.mitmOhosRemovePageFailed(ca.subject),
      );

  static Future<void> _openPage(
    Future<void> Function() open,
    String failure,
  ) async {
    try {
      await open();
    } on PlatformException catch (error) {
      commonPrint.log(
        'Opening the certificate page failed: ${error.code} ${error.message}',
        logLevel: LogLevel.warning,
      );
      throw MessageException(failure);
    }
  }
}
