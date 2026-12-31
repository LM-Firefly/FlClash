import 'dart:convert';
import 'dart:typed_data';

import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:system/system.dart';

import 'app_localizations.dart';
import 'exception.dart';
import 'mitm_trust_guided.dart';
import 'print.dart';

/// The name of the leaf the Core signs for a trust store to verify.
const mitmCheckHost = 'mitm-check.flclash.invalid';

const mitmCertificateFileName = 'FlClash CA.crt';

/// Named by the CA, so that a renewed one saved beside it is told apart.
String mitmSavedFileName(MitmCertificate ca) => '${ca.subject}.crt';

/// Only [MitmTrustCheck.ready] names the CA to record as trusted.
class MitmTrustCheck {
  const MitmTrustCheck.ready(
    String this.fingerprint, {
    this.systemStore = false,
    this.rootAvailable = false,
  }) : trust = MitmTrust.ready,
       missingStores = const [],
       untrustedStores = const [],
       certutilInstall = null;

  const MitmTrustCheck.notGenerated() : this.byHost(MitmTrust.notGenerated);

  const MitmTrustCheck.notInstalled({this.rootAvailable = false})
    : trust = MitmTrust.notInstalled,
      fingerprint = null,
      systemStore = false,
      missingStores = const [],
      untrustedStores = const [],
      certutilInstall = null;

  const MitmTrustCheck.untrusted() : this.byHost(MitmTrust.untrusted);

  const MitmTrustCheck.byHost(
    this.trust, {
    this.missingStores = const [],
    this.untrustedStores = const [],
    this.certutilInstall,
  }) : fingerprint = null,
       systemStore = false,
       rootAvailable = false;

  final MitmTrust trust;

  final String? fingerprint;

  /// Android: every app trusts it, not only those that trust user CAs.
  final bool systemStore;

  final bool rootAvailable;

  /// Linux: the browsers whose databases still lack the CA, by name.
  final List<String> missingStores;

  /// Linux: the browsers that hold the CA without trusting it for TLS.
  final List<String> untrustedStores;

  /// Linux: the command that installs certutil, which those databases need.
  final String? certutilInstall;
}

sealed class MitmTrustStore {}

abstract interface class HostMitmTrustStore implements MitmTrustStore {
  Future<MitmTrustCheck> check();

  /// Null where it was left alone, as a Developer build leaves it.
  Future<MitmInstallOutcome?> install();

  Future<MitmRemoveOutcome?> remove();

  Future<bool> regenerate();
}

abstract interface class AppMitmTrustStore implements MitmTrustStore {
  /// [issueLeaf] signs a leaf for [mitmCheckHost], for a store that can only
  /// verify a chain.
  Future<MitmTrustCheck> check(
    MitmCertificate ca,
    Future<String> Function() issueLeaf,
  );

  Future<MitmInstallOutcome> install(MitmCertificate ca);

  /// Takes [ca] out of the store; the CA itself stays with the Core.
  Future<MitmRemoveOutcome> remove(MitmCertificate ca);
}

AppMitmTrustStore? appMitmTrustStore() =>
    switch ((androidCertificates, iosCertificates, ohosCertificates)) {
      (final android?, _, _) => AndroidMitmTrustStore(android),
      (_, final ios?, _) => IosMitmTrustStore(ios),
      (_, _, final ohos?) => OhosMitmTrustStore(ohos),
      _ => null,
    };

Uint8List mitmCertificateDer(MitmCertificate ca) => pemDer(ca.pem);

Uint8List pemDer(String pem) {
  final body = const LineSplitter()
      .convert(pem)
      .where((line) => line.isNotEmpty && !line.startsWith('-----'))
      .join();
  return base64.decode(body.trim());
}

class AndroidMitmTrustStore implements AppMitmTrustStore {
  AndroidMitmTrustStore(this._certificates);

  final AndroidCertificatesApi _certificates;

  @override
  Future<MitmTrustCheck> check(
    MitmCertificate ca,
    Future<String> Function() issueLeaf,
  ) async {
    final found = await _certificates.locate(mitmCertificateDer(ca));
    return found.user || found.system
        ? MitmTrustCheck.ready(
            found.fingerprint,
            systemStore: found.system,
            rootAvailable: found.rootAvailable,
          )
        : MitmTrustCheck.notInstalled(rootAvailable: found.rootAvailable);
  }

  /// Tries the system store with su first; a denied su falls back to the
  /// user store.
  @override
  Future<MitmInstallOutcome> install(MitmCertificate ca) async {
    final der = mitmCertificateDer(ca);
    if ((await _certificates.locate(der)).rootAvailable) {
      final RootInstall installed;
      try {
        installed = await _certificates.installAsRoot(der);
      } on PlatformException catch (error) {
        commonPrint.log(
          'Installing the MITM certificate with root failed: ${error.message}',
          logLevel: LogLevel.warning,
        );
        throw MessageException(currentAppLocalizations.mitmSystemStoreFailed);
      }
      switch (installed) {
        case RootInstall.installed:
          return MitmInstallOutcome.installed;
        case RootInstall.untilReboot:
          return MitmInstallOutcome.untilReboot;
        case RootInstall.denied:
          break;
      }
    }
    return switch (await _certificates.installForUser(
      der,
      ca.subject,
      mitmSavedFileName(ca),
    )) {
      UserInstall.prompted => MitmInstallOutcome.prompted,
      UserInstall.saved => MitmInstallOutcome.saved,
      UserInstall.unavailable => throw MessageException(
        currentAppLocalizations.mitmSystemStoreFailed,
      ),
    };
  }

  /// An app cannot remove a user certificate.
  @override
  Future<MitmRemoveOutcome> remove(MitmCertificate ca) async {
    final der = mitmCertificateDer(ca);
    final found = await _certificates.locate(der);
    if (found.system &&
        (!found.rootAvailable || !await _certificates.removeAsRoot(der))) {
      return MitmRemoveOutcome.needsRoot;
    }
    return found.user ? MitmRemoveOutcome.userStore : MitmRemoveOutcome.removed;
  }
}
