import 'package:fl_clash/common/app_localizations.dart';
import 'package:fl_clash/core/error_message.dart';
import 'package:fl_clash/host/run.dart';
import 'package:fl_clash/host/run_labels.dart';
import 'package:fl_clash/providers/action.dart';

/// Null for a port and for a list of failures, which banners of their own tell of.
String? runNoticeMessage(RunNotice notice) {
  final l10n = currentAppLocalizations;
  String worded(Object error) => userFacingErrorMessage(error, l10n);
  return switch (notice.kind) {
    NoticeKind.coreFailed => runFailureMessage(notice.why!, l10n),
    NoticeKind.coreLost => l10n.coreStoppedWithReason(
      runFailureMessage(notice.why!, l10n),
    ),
    NoticeKind.downloadFailed => worded(resourceError(notice.error!)),
    NoticeKind.saveFailed => [
      l10n.settingsNotSaved,
      worded(notice.error!),
    ].join('\n'),
    NoticeKind.tunFailed => switch (notice) {
      RunNotice(why: RunFailure(:final fault?)) =>
        '${l10n.tunStartFailed}\n${fault.reasonLabel}',
      RunNotice(why: RunFailure(code: 'damaged_install')) =>
        l10n.helperCorruptTip,
      RunNotice(why: RunFailure(code: 'not_own_data')) =>
        l10n.portableTunUnavailable,
      _ => l10n.tunAuthorizationFailed,
    },
    NoticeKind.portRefused => null,
    NoticeKind.pickFailed => l10n.changeProxyFailedTip,
    NoticeKind.updateFailed when notice.failures.isNotEmpty => null,
    NoticeKind.proxyFailed when notice.why!.code == 'proxy_needs_admin' =>
      l10n.systemProxyNeedsAdmin,
    NoticeKind.proxyFailed => l10n.systemProxyFailed(notice.why!.message ?? ''),
    NoticeKind.applyFailed ||
    NoticeKind.settingsFailed ||
    NoticeKind.startFailed ||
    NoticeKind.stopFailed ||
    NoticeKind.actionFailed ||
    NoticeKind.updateFailed => worded(notice.error!),
  };
}
