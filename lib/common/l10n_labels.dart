import 'package:fl_clash/enum/enum.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/color.dart';

import 'app_localizations.dart';

extension PageLabelL10n on PageLabel {
  String get label {
    final appLocalizations = currentAppLocalizations;
    return switch (this) {
      PageLabel.dashboard => appLocalizations.dashboard,
      PageLabel.proxies => appLocalizations.proxies,
      PageLabel.profiles => appLocalizations.profiles,
      PageLabel.tools => appLocalizations.tools,
      PageLabel.logs => appLocalizations.logs,
      PageLabel.requests => appLocalizations.requests,
      PageLabel.resources => appLocalizations.resources,
      PageLabel.dns => appLocalizations.dnsQueries,
      PageLabel.usage => appLocalizations.trafficUsage,
      PageLabel.lookup => appLocalizations.lookup,
    };
  }
}

extension UpdateChannelL10n on UpdateChannel {
  String get label {
    final appLocalizations = currentAppLocalizations;
    return switch (this) {
      UpdateChannel.stable => appLocalizations.updateChannelStable,
      UpdateChannel.pre => appLocalizations.updateChannelPre,
    };
  }
}

extension DnsQueryInitiatorL10n on DnsQueryInitiator {
  String get label {
    final appLocalizations = currentAppLocalizations;
    return switch (this) {
      DnsQueryInitiator.app => appLocalizations.app,
      DnsQueryInitiator.rule => appLocalizations.rule,
      DnsQueryInitiator.direct => appLocalizations.direct,
      DnsQueryInitiator.proxy => appLocalizations.proxies,
      DnsQueryInitiator.other => appLocalizations.other,
    };
  }
}

extension ModeL10n on Mode {
  String get label {
    final appLocalizations = currentAppLocalizations;
    return switch (this) {
      Mode.rule => appLocalizations.rule,
      Mode.global => appLocalizations.global,
      Mode.direct => appLocalizations.direct,
    };
  }
}

extension ProxiesTypeL10n on ProxiesType {
  String get label {
    final appLocalizations = currentAppLocalizations;
    return switch (this) {
      ProxiesType.tab => appLocalizations.tab,
      ProxiesType.list => appLocalizations.list,
    };
  }
}

extension ProxyCardTypeL10n on ProxyCardType {
  String get label {
    final appLocalizations = currentAppLocalizations;
    return switch (this) {
      ProxyCardType.loose => appLocalizations.loose,
      ProxyCardType.standard => appLocalizations.standard,
      ProxyCardType.compact => appLocalizations.compact,
    };
  }
}

extension HotActionL10n on HotAction {
  String get label {
    final appLocalizations = currentAppLocalizations;
    return switch (this) {
      HotAction.start => appLocalizations.actionStart,
      HotAction.view => appLocalizations.actionView,
      HotAction.mode => appLocalizations.actionMode,
      HotAction.proxy => appLocalizations.actionProxy,
      HotAction.tun => appLocalizations.actionTun,
      HotAction.ruleMode => appLocalizations.actionRuleMode,
      HotAction.globalMode => appLocalizations.actionGlobalMode,
      HotAction.directMode => appLocalizations.actionDirectMode,
      HotAction.delayTest => appLocalizations.actionDelayTest,
      HotAction.updateProfiles => appLocalizations.actionUpdateProfiles,
      HotAction.copyEnv => appLocalizations.copyEnvVar,
      HotAction.exit => appLocalizations.exit,
    };
  }
}

extension MitmListL10n on MitmList {
  String get label {
    final appLocalizations = currentAppLocalizations;
    return switch (this) {
      MitmList.hostname => appLocalizations.hostname,
      MitmList.urlRewrite => appLocalizations.urlRewrite,
      MitmList.headerRewrite => appLocalizations.headerRewrite,
      MitmList.bodyRewrite => appLocalizations.bodyRewrite,
      MitmList.mapLocal => appLocalizations.mapLocal,
      MitmList.requestBodyMock => appLocalizations.requestBodyMock,
      MitmList.clientSourceAddress => appLocalizations.clientSourceAddress,
      MitmList.skipVerifyHostname => appLocalizations.skipVerifyHostname,
      MitmList.script => appLocalizations.script,
    };
  }
}

extension RestoreOptionL10n on RestoreOption {
  String get label {
    final appLocalizations = currentAppLocalizations;
    return switch (this) {
      RestoreOption.all => appLocalizations.restoreAll,
      RestoreOption.onlyProfiles => appLocalizations.restoreOnlyProfiles,
    };
  }

  String get desc {
    final appLocalizations = currentAppLocalizations;
    return switch (this) {
      RestoreOption.all => appLocalizations.restoreAllDesc,
      RestoreOption.onlyProfiles => appLocalizations.restoreOnlyProfilesDesc,
    };
  }
}

extension ColorStyleL10n on ColorStyle {
  String get label {
    final appLocalizations = currentAppLocalizations;
    return switch (this) {
      ColorStyle.vivid => appLocalizations.vividStyle,
      ColorStyle.tinted => appLocalizations.tintedStyle,
      ColorStyle.soft => appLocalizations.softStyle,
      ColorStyle.monochrome => appLocalizations.monochromeScheme,
    };
  }
}

extension LocaleL10n on Locale {
  String get label {
    final appLocalizations = currentAppLocalizations;
    return switch (toString()) {
      'en' => appLocalizations.en,
      'es' => appLocalizations.es,
      'fr' => appLocalizations.fr,
      'ja' => appLocalizations.ja,
      'ko' => appLocalizations.ko,
      'ru' => appLocalizations.ru,
      'zh' => appLocalizations.zhCN,
      final code => code,
    };
  }
}

extension ConnectionFailureKindL10n on ConnectionFailureKind {
  String get label {
    final appLocalizations = currentAppLocalizations;
    return switch (this) {
      ConnectionFailureKind.timeout => appLocalizations.timeout,
      ConnectionFailureKind.refused => appLocalizations.failureRefused,
      ConnectionFailureKind.unreachable => appLocalizations.failureUnreachable,
      ConnectionFailureKind.dns => appLocalizations.failureDns,
      ConnectionFailureKind.handshake => appLocalizations.failureHandshake,
      ConnectionFailureKind.other => appLocalizations.failureOther,
    };
  }
}

extension DecryptionOutcomeL10n on DecryptionOutcome {
  String get label {
    final appLocalizations = currentAppLocalizations;
    return switch (this) {
      DecryptionOutcome.decrypted => appLocalizations.connectionsDecrypted,
      DecryptionOutcome.relayed => appLocalizations.connectionsUndecrypted,
      DecryptionOutcome.failed => appLocalizations.connectionsDecryptionFailed,
    };
  }
}

extension UndecryptedReasonL10n on UndecryptedReason {
  String get tip {
    final appLocalizations = currentAppLocalizations;
    return switch (this) {
      UndecryptedReason.pressure => appLocalizations.undecryptedMemory,
      UndecryptedReason.sessions => appLocalizations.undecryptedSessions,
      UndecryptedReason.untrusted => appLocalizations.undecryptedUntrusted,
      UndecryptedReason.silent => appLocalizations.undecryptedSilent,
      UndecryptedReason.serverFirst ||
      UndecryptedReason.foreign ||
      UndecryptedReason.malformed => appLocalizations.undecryptedNotHttp,
      UndecryptedReason.protocol => appLocalizations.undecryptedProtocol,
      UndecryptedReason.unlisted => appLocalizations.undecryptedUnlisted,
      UndecryptedReason.cut => appLocalizations.undecryptedCut,
      UndecryptedReason.unaccepted => appLocalizations.undecryptedUnaccepted,
      UndecryptedReason.refused =>
        appLocalizations.mitmClientRefusedCertificate,
      UndecryptedReason.unfinished => appLocalizations.undecryptedUnfinished,
      UndecryptedReason.unsigned => appLocalizations.undecryptedUnsigned,
      UndecryptedReason.other => appLocalizations.undecryptedOther,
    };
  }
}

extension ConnectionEndReasonL10n on ConnectionEndReason {
  /// Null for [ConnectionEndReason.failed], which the failure itself names.
  String? get label {
    final appLocalizations = currentAppLocalizations;
    return switch (this) {
      ConnectionEndReason.local => appLocalizations.connectionEndLocal,
      ConnectionEndReason.remote => appLocalizations.connectionEndRemote,
      ConnectionEndReason.finished => appLocalizations.connectionEndFinished,
      ConnectionEndReason.timeout => appLocalizations.timeout,
      ConnectionEndReason.reset => appLocalizations.connectionEndReset,
      ConnectionEndReason.core => appLocalizations.connectionEndCore,
      ConnectionEndReason.error => appLocalizations.error,
      ConnectionEndReason.failed => null,
    };
  }
}

extension RecordFacetKindL10n on RecordFacetKind {
  String? get title {
    final appLocalizations = currentAppLocalizations;
    return switch (this) {
      RecordFacetKind.network => appLocalizations.protocol,
      RecordFacetKind.rule => appLocalizations.rule,
      RecordFacetKind.level => appLocalizations.filter,
      RecordFacetKind.mitm ||
      RecordFacetKind.app ||
      RecordFacetKind.proxy ||
      RecordFacetKind.type ||
      RecordFacetKind.initiator ||
      RecordFacetKind.cache ||
      RecordFacetKind.rcode => null,
    };
  }
}

extension TailnetPhaseL10n on TailnetPhase {
  String get label {
    final appLocalizations = currentAppLocalizations;
    return switch (this) {
      TailnetPhase.off => appLocalizations.tailnetOff,
      TailnetPhase.idle => appLocalizations.tailnetIdle,
      TailnetPhase.connecting => appLocalizations.connecting,
      TailnetPhase.suspended => appLocalizations.suspended,
      TailnetPhase.needsLogin => appLocalizations.needsSignIn,
      TailnetPhase.needsApproval => appLocalizations.needsApproval,
      TailnetPhase.connected => appLocalizations.connected,
      TailnetPhase.failed => appLocalizations.tailnetFailed,
    };
  }
}

const _shownSkipped = 8;
const _shownSkippedLength = 80;

String skippedImportText(List<String> skipped) {
  final shown = [
    for (final item in skipped.take(_shownSkipped))
      item.length > _shownSkippedLength
          ? '${item.characters.take(_shownSkippedLength)}…'
          : item,
    if (skipped.length > _shownSkipped) '…',
  ];
  return currentAppLocalizations.customImportSkipped(
    skipped.length,
    shown.join('\n'),
  );
}
