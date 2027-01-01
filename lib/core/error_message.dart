import 'dart:async';

import 'package:fl_clash/common/exception.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:flutter/services.dart' show PlatformException;

import 'api/errors.dart';
import 'network_error.dart';
import 'smart_app_control.dart';
import 'tunnel/host.dart';

/// The limits `services/host/src/backup/mod.rs` keeps to.
const maxBackupFiles = 4096;
const maxBackupMegabytes = 512;

String policyBlockedMessage(
  String osError,
  AppLocalizations appLocalizations,
) => switch (smartAppControlStateReader()) {
  SmartAppControlState.on || SmartAppControlState.evaluation =>
    appLocalizations.coreBlockedBySmartAppControlTip,
  _ => appLocalizations.coreBlockedByPolicyTip(osError),
};

/// How the Core's log line begins when it closed every connection to stay within its memory limit.
const _memoryWatchdog = '[OOM] memory watchdog triggered';

/// What a banner says of an error the Core logged; the log keeps the line itself.
String coreLogMessage(String text, AppLocalizations appLocalizations) =>
    text.startsWith(_memoryWatchdog)
    ? appLocalizations.memoryLowDisconnected
    : text;

String userFacingErrorMessage(Object error, AppLocalizations appLocalizations) {
  return networkErrorMessage(error, appLocalizations) ??
      switch (error) {
        AgeSecretKeyRequiredException() =>
          appLocalizations.ageSecretKeyRequiredTip,
        CoreMethodException(code: 'age_key_invalid') =>
          appLocalizations.ageSecretKeyInvalid,
        CoreMethodException(code: 'age_undecryptable') =>
          appLocalizations.ageUndecryptable,
        CoreMethodException(code: 'update_not_verified') =>
          appLocalizations.updateNotVerified,
        CoreMethodException(code: 'system_download') =>
          appLocalizations.updateDownloadFailed,
        CoreMethodException(code: 'update_not_installed') =>
          appLocalizations.updateInstallFailed,
        CoreMethodException(code: 'dns_exit_unusable') =>
          appLocalizations.dnsExitUnusable,
        CoreMethodException(code: 'rule_set_empty') =>
          appLocalizations.ruleSetEmptyTip,
        CoreMethodException(code: 'rule_set_invalid') =>
          appLocalizations.ruleSetInvalidTip,
        CoreMethodException(code: 'invalid_backup') =>
          appLocalizations.invalidBackupFile,
        CoreMethodException(code: 'newer_backup') =>
          appLocalizations.backupFromNewerVersion,
        CoreMethodException(code: 'unreadable_backup') =>
          appLocalizations.backupUnreadable,
        CoreMethodException(code: 'backup_too_many_files') =>
          appLocalizations.backupTooManyFiles(maxBackupFiles),
        CoreMethodException(code: 'backup_too_large') =>
          appLocalizations.backupTooLarge(maxBackupMegabytes),
        CoreMethodException(code: 'web_dav_login') =>
          appLocalizations.webDavWrongLogin,
        CoreMethodException(code: 'web_dav_address') =>
          appLocalizations.webDavWrongAddress,
        CoreMethodException(code: 'web_dav_full') =>
          appLocalizations.webDavFull,
        CoreMethodException(code: 'web_dav_unsupported') =>
          appLocalizations.webDavUnsupported,
        CoreMethodException(code: 'web_dav_taken') =>
          appLocalizations.webDavNameTaken,
        CoreMethodException(code: 'backup_busy') => appLocalizations.backupBusy,
        CoreMethodException(code: 'trust_system_store') =>
          appLocalizations.mitmSystemStoreFailed,
        CoreMethodException(code: 'trust_certutil_missing', :final message) =>
          appLocalizations.mitmCertutilMissing(message),
        CoreMethodException(code: 'vpn_permission') =>
          appLocalizations.vpnPermissionNotGranted,
        CoreMethodException(code: 'service') =>
          appLocalizations.vpnServiceStartFailed,
        CoreMethodException(code: 'service_stop') =>
          appLocalizations.vpnStopTimedOut,
        CoreMethodException(
          details: {'kind': 'conflict', 'state': 'core_outdated'},
        ) =>
          appLocalizations.coreOutdatedTip,
        CoreMethodException(
          details: {'kind': 'conflict', 'state': 'no_rules'},
        ) =>
          appLocalizations.downloadWithoutConfigTip,
        CoreMethodException(
          details: {
            'kind': 'unavailable',
            'target': 'storage' || 'disk' || 'settings' || 'erase',
          },
          :final message,
        ) =>
          appLocalizations.storageFailed(message),
        CoreMethodException(isCoreUnavailable: true) =>
          appLocalizations.coreUnavailableTip,
        CoreMethodException(:final rejection) => rejection,
        TimeoutException() || PlatformException(code: 'unsent') =>
          appLocalizations.coreUnavailableTip,
        TunnelStartException(code: TunnelStartException.permissionCode) =>
          appLocalizations.tunnelPermissionNotGranted,
        TunnelStartException(:final message) =>
          '${appLocalizations.vpnServiceStartFailed}\n$message',
        TunnelStopTimeout() => appLocalizations.vpnStopTimedOut,
        _ => error.toString(),
      };
}
