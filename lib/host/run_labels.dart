import 'package:fl_clash/common/app_localizations.dart';
import 'package:fl_clash/core/error_message.dart';
import 'package:fl_clash/l10n/l10n.dart';

import 'generated/host_api.dart';

extension ServiceFaultL10n on ServiceFault {
  String get serviceLabel {
    final appLocalizations = currentAppLocalizations;
    final kind = switch (service) {
      FaultService.mixed => appLocalizations.mixedPort,
      FaultService.http => appLocalizations.httpPort,
      FaultService.socks => appLocalizations.socksPort,
      FaultService.redir => appLocalizations.redirPort,
      FaultService.tproxy => appLocalizations.tproxyPort,
      FaultService.tun => appLocalizations.tun,
      FaultService.dns => appLocalizations.dnsServer,
      FaultService.mesh => appLocalizations.tailscale,
      FaultService.listener => appLocalizations.inbound,
    };
    return [kind, ?name, ?address].join(' ');
  }

  String get reasonLabel {
    final appLocalizations = currentAppLocalizations;
    return switch (reason) {
      FaultReason.addressInUse => appLocalizations.faultAddressInUse,
      FaultReason.addressNotAvailable =>
        appLocalizations.faultAddressNotAvailable,
      FaultReason.permissionDenied => appLocalizations.faultPermissionDenied,
      FaultReason.other => message,
    };
  }
}

/// Why the Core did not start, or went, in the words of the host.
String runFailureMessage(
  RunFailure failure,
  AppLocalizations appLocalizations,
) {
  final code = failure.code;
  final message = failure.message ?? '';
  if (failure.policyError case final osError?) {
    return policyBlockedMessage('$osError', appLocalizations);
  }
  return [
    if (message.isEmpty) appLocalizations.coreStoppedDesc else message,
    if (code != null) '[$code]',
  ].join(' ');
}
