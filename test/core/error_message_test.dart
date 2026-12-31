import 'dart:async';
import 'dart:io';

import 'package:fl_clash/common/app_localizations.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/core/smart_app_control.dart';
import 'package:fl_clash/host/run.dart';
import 'package:fl_clash/host/run_labels.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/trust_sample.dart';

void main() {
  late AppLocalizations appLocalizations;

  setUpAll(() async {
    appLocalizations = loadAppLocalizations(const Locale('en'));
  });

  test('names the backup limits the host keeps to', () {
    final host = File('services/host/src/backup/mod.rs').readAsStringSync();
    expect(host, contains('MAX_FILES: usize = $maxBackupFiles;'));
    expect(host, contains('MAX_BYTES: u64 = $maxBackupMegabytes << 20;'));
  });

  test('knows the line the Core logs when it runs short of memory', () {
    final sampler = File('concord/crates/engine/src/oom/sampler.rs');
    final logged = RegExp(
      r'"(\[OOM\] [^"]*; closed connections[^"]*)"',
    ).firstMatch(sampler.readAsStringSync())![1]!;
    expect(
      coreLogMessage(logged, appLocalizations),
      appLocalizations.memoryLowDisconnected,
    );
  });

  test('leaves bare socket and timeout errors to the caller', () {
    expect(
      networkErrorMessage(const SocketException('refused'), appLocalizations),
      isNull,
    );
    expect(
      networkErrorMessage(TimeoutException('core'), appLocalizations),
      isNull,
    );
    expect(networkErrorMessage(StateError('boom'), appLocalizations), isNull);
  });

  test('maps WebDAV status failures like any HTTP response', () {
    expect(
      networkErrorMessage(
        const CoreMethodException(
          code: 'request_bad_response',
          message: '401 for PUT',
          details: {'status': 401},
        ),
        appLocalizations,
      ),
      appLocalizations.networkAccessDeniedError(401),
    );
  });

  test('maps Core request failures by their code and status', () {
    expect(
      networkErrorMessage(
        const CoreMethodException(
          code: 'request_bad_response',
          message: '403 Forbidden',
          details: {'status': 403},
        ),
        appLocalizations,
      ),
      appLocalizations.networkAccessDeniedError(403),
    );
    expect(
      networkErrorMessage(
        const CoreMethodException(
          code: 'request_bad_response',
          message: '503 Service Unavailable',
          details: {'status': 503},
        ),
        appLocalizations,
      ),
      appLocalizations.networkServerError(503),
    );
    expect(
      networkErrorMessage(
        const CoreMethodException(
          code: 'request_timeout',
          message: 'no whole answer in time',
        ),
        appLocalizations,
      ),
      appLocalizations.networkTimeoutError,
    );
    expect(
      networkErrorMessage(
        const CoreMethodException(code: 'request_error', message: 'odd'),
        appLocalizations,
      ),
      appLocalizations.networkRequestFailed('odd'),
    );
  });

  test('names why a request of the host failed', () {
    final texts = {
      'request_timeout': appLocalizations.networkTimeoutError,
      'request_dns': appLocalizations.networkHostLookupError,
      'request_tls': appLocalizations.networkTlsError,
      'request_tls_unsupported': appLocalizations.networkTlsUnsupportedError,
      'request_connection': appLocalizations.networkConnectionError,
    };
    for (final MapEntry(key: code, value: text) in texts.entries) {
      final error = CoreMethodException(code: code, message: 'why');
      expect(networkErrorMessage(error, appLocalizations), text, reason: code);
    }
  });

  test('says why the host could not have a CA trusted', () {
    final sample = readTrustSample()['errors']! as Map;
    String text(String name) => userFacingErrorMessage(
      CoreMethodException(code: sample[name] as String, message: 'why'),
      appLocalizations,
    );

    expect(text('failed'), 'why');
    expect(text('not_taken'), appLocalizations.mitmSystemStoreFailed);
    expect(
      text('certutil_missing'),
      appLocalizations.mitmCertutilMissing('why'),
    );
  });

  test('says why a DNS exit cannot take a name', () {
    const error = CoreMethodException(code: 'dns_exit_unusable', message: '-');
    expect(
      userFacingErrorMessage(error, appLocalizations),
      appLocalizations.dnsExitUnusable,
    );
  });

  test('uses the Core message for non-request failures', () {
    expect(
      userFacingErrorMessage(
        const CoreMethodException(
          code: 'provider_update_error',
          message: 'proxy 0: unsupported type',
        ),
        appLocalizations,
      ),
      'proxy 0: unsupported type',
    );
  });

  test('says the Core is not running when it cannot be reached', () {
    for (final code in const [
      'core_unavailable',
      'transport_disconnected',
      'transport_error',
    ]) {
      expect(
        userFacingErrorMessage(
          CoreMethodException(code: code, message: 'Core is not connected'),
          appLocalizations,
        ),
        'The core is not running. Try again once it has started.',
        reason: code,
      );
    }
    expect(
      userFacingErrorMessage(
        const CoreMethodException(code: 'core_unavailable', message: ''),
        lookupAppLocalizations(const Locale('zh')),
      ),
      '核心未运行，请在核心启动后重试',
    );
  });

  test('says in every language that the Core is outdated or has no rules', () {
    const raw = 'said by the Core';
    for (final state in ['core_outdated', 'no_rules']) {
      final error = CoreMethodException.fromError({
        'message': raw,
        'data': {'kind': 'conflict', 'state': state},
      });
      final told = {
        for (final locale in AppLocalizations.supportedLocales)
          locale: userFacingErrorMessage(error, lookupAppLocalizations(locale)),
      };
      expect(told.values, isNot(contains(contains(raw))));
      expect(told.values.toSet(), hasLength(told.length));
    }
  });

  group('a Core start that fails', () {
    test('calls a Core that never answers unavailable', () {
      final silent = TimeoutException('Core method core.hello timed out');

      expect(
        userFacingErrorMessage(silent, appLocalizations),
        appLocalizations.coreUnavailableTip,
      );
    });
  });

  test('words a pause that did not reach the VPN', () {
    expect(
      userFacingErrorMessage(
        PlatformException(code: 'unsent', message: 'raw'),
        appLocalizations,
      ),
      appLocalizations.coreUnavailableTip,
    );
  });

  group('a Core launch the system forbade', () {
    String reason(String message, {int? policyError}) => runFailureMessage(
      RunFailure(
        code: 'start_failed',
        message: message,
        policyError: policyError,
      ),
      appLocalizations,
    );

    tearDown(() {
      smartAppControlStateReader = readSmartAppControlState;
    });

    test('names Smart App Control when it is on', () {
      smartAppControlStateReader = () => SmartAppControlState.on;

      expect(
        reason('it failed', policyError: 577),
        appLocalizations.coreBlockedBySmartAppControlTip,
      );
    });

    test('names the generic policy with its error code otherwise', () {
      smartAppControlStateReader = () => SmartAppControlState.off;

      expect(
        reason('it failed', policyError: 577),
        appLocalizations.coreBlockedByPolicyTip('577'),
      );
    });

    test('leaves other start failures on the raw description', () {
      smartAppControlStateReader = () => SmartAppControlState.on;

      expect(
        reason('no answer (os error 2)'),
        'no answer (os error 2) [start_failed]',
      );
    });
  });
}
