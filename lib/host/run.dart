import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:fl_clash/common/file.dart';
import 'package:fl_clash/common/system.dart';
import 'package:fl_clash/core/api/dto.dart';
import 'package:fl_clash/core/api/errors.dart';
import 'package:fl_clash/core/tunnel/host.dart' show TunnelBelow, TunnelPause;
import 'package:fl_clash/models/models.dart';

import 'generated/host_api.dart';
import 'host_cache.dart';
import 'host_client.dart';
import 'state_rows.dart';

export 'generated/host_api.dart'
    show
        Applied,
        AppliedFallback,
        AppliedNothing,
        AppliedProfile,
        AppliedSummary,
        AppliedUnknown,
        CoreStatus,
        CurrentNetwork,
        FaultReason,
        FaultService,
        GroupChoice,
        LinkKind,
        Lacking,
        Landing,
        LandingChoices,
        LandingFault,
        McpFault,
        NetworkKind,
        NetworkReport,
        NoticeKind,
        OutboundRef,
        PasswordRequest,
        ProfilePreview,
        ProviderKind,
        ProxyChoice,
        Resource,
        ResourceGeo,
        ResourceIconSet,
        ResourceModule,
        ResourceProfile,
        ResourceRuleSet,
        ResourceScript,
        RunFailure,
        RunNotice,
        RunStatus,
        ServiceFault,
        SkippedRule,
        Takeover,
        TakeoverFailed,
        TakeoverOff,
        TakeoverOn,
        TakeoverPending,
        TunnelAddress,
        UpdateFailure,
        Warning,
        WarningSubject,
        WifiSsidPermission,
        autostartTopic,
        hotkeysTopic,
        mcpFaultTopic,
        mcpHandedTopic,
        networkTopic,
        noticesTopic,
        passwordTopic,
        rememberedTopic,
        runTopic,
        updateFailuresTopic,
        updatingTopic;

const _untilUserAnswers = Duration(days: 1);

extension AppliedConfig on Applied {
  int? get profileId => switch (this) {
    AppliedProfile(:final id) => id,
    _ => null,
  };

  AppliedSummary? get summary => switch (this) {
    AppliedProfile(:final summary) => summary,
    _ => null,
  };

  /// The [summary], and of the empty config one that counts nothing.
  AppliedSummary? get counts => switch (this) {
    AppliedFallback() => const AppliedSummary(
      groups: 0,
      proxies: 0,
      rules: 0,
      mitm: false,
    ),
    _ => summary,
  };
}

extension TakeoverFailure on Takeover {
  RunFailure? get why => switch (this) {
    TakeoverFailed(:final why) => why,
    _ => null,
  };
}

extension RunConfig on RunStatus {
  /// Without such a Core the host lists what the config has.
  bool get hasConfig =>
      core == CoreStatus.connected && applied is! AppliedNothing;
}

/// What each kind has in its `detail`.
extension RunNoticeDetail on RunNotice {
  CoreMethodException? get error => switch (detail) {
    {'data': _} && final JsonMap error => CoreMethodException.fromError(error),
    _ => null,
  };

  RunFailure? get why => switch (detail) {
    {'data': _} => null,
    final JsonMap why => RunFailure.fromJson(why),
    _ => null,
  };

  int? get port => switch (detail) {
    final int port => port,
    _ => null,
  };

  List<UpdateFailure> get failures => switch (detail) {
    final List<Object?> all => [...all.map(UpdateFailure.fromJson)],
    _ => const [],
  };
}

extension WarningStatement on Warning {
  String get statement {
    final name = subject?.name;
    return name != null && message.startsWith('$name: ')
        ? message.substring(name.length + 2)
        : message;
  }
}

extension WarningGroups on Iterable<Warning> {
  List<Warning> get warnings => [
    for (final item in this)
      if (item.level == 'warning') item,
  ];

  List<List<Warning>> get grouped {
    final groups = <Object, List<Warning>>{};
    for (final item in this) {
      final shared = item.key != null || item.subject != null;
      final id = shared ? (item.code, item.key, item.statement) : Object();
      (groups[id] ??= []).add(item);
    }
    return [...groups.values];
  }
}

/// In [updatingTopic] while every subscription is updated.
const allProfilesKey = 'profiles';

typedef NetworkState = ({bool wifi, bool vpn});

/// Null until the host has made the first, and on a desktop.
final vpnOptionsTopic = HostTopic<VpnOptions?>(
  'vpn_options',
  (json) => json == null ? null : _vpnOptionsOf(json),
);

VpnOptions _vpnOptionsOf(Object? json) => VpnOptions.fromJson(json! as JsonMap);

/// What decides whether the run goes on, in order, for a system or an extension
/// that judges by itself, and whether the host finds it paused by them.
typedef JudgedRules = ({List<Object?> rules, bool paused});

/// Null while on demand is off.
final onDemandRulesTopic = HostTopic<JudgedRules?>(
  'on_demand',
  (json) => switch (json as JsonMap?) {
    null => null,
    final it => (
      rules: it['rules']! as List<Object?>,
      paused: it['paused']! as bool,
    ),
  },
);

final runTopics = <HostTopic<Object?>>[
  runTopic,
  onDemandRulesTopic,
  vpnOptionsTopic,
  noticesTopic,
  updatingTopic,
  updateFailuresTopic,
  passwordTopic,
  networkTopic,
  autostartTopic,
  hotkeysTopic,
  system.hasTunnelExtension ? mcpHandedTopic : mcpFaultTopic,
];

/// The `config.apply` to start a tunnel with, and the number that tells the
/// host it was.
typedef CarriedConfig = ({
  int number,
  JsonMap apply,
  VpnOptions options,
  bool pausesHere,
});

extension UpdateFailureError on UpdateFailure {
  CoreMethodException get error =>
      CoreMethodException.fromError({'message': message, 'data': data});
}

extension RunCommands on HostClient {
  Future<void> beginRun({bool afterCrash = false}) =>
      send(HostApi.runBegin(afterCrash: afterCrash));

  /// Whether it worked shows in [runTopic], and a failure in [noticesTopic].
  Future<void> startRun() => send(HostApi.runStart());

  /// The revision from which [runTopic] shows it.
  Future<int> stopRun() async {
    final (:method, :params, :decode) = HostApi.runStop();
    return (await command(method, params: params, decode: decode)).rev;
  }

  /// Has the run go on in the network it is paused in until that is left, or
  /// with [on] false takes that back. Refused in a Wi-Fi without a name.
  Future<void> resumeRun({required bool on}) => send(HostApi.runResume(on: on));

  /// Has the VPN set up again with the options as they are now.
  Future<void> renewRun() => send(HostApi.runRenew());

  Future<void> restartCore() => send(HostApi.runRestart());

  Future<void> retryTun() => send(HostApi.runRetryTun());

  Future<void> retryProxy() => send(HostApi.runRetryProxy());

  /// Completes once the Core took the config, which it is not sent again when
  /// it already runs it, unless [force].
  Future<void> applyConfig({bool force = false}) =>
      send(HostApi.runApply(force: force));

  /// What was tried already is not tried again.
  Future<void> applyOwnEdits() => send(HostApi.runApplyOwn());

  Future<void> applyConfigLater() => send(HostApi.runApplyLater());

  Future<void> wifiPermissionChanged() => send(HostApi.runWifiPermission());

  /// The permission the system gives the host. The user may be asked for as
  /// long as they like.
  Future<WifiSsidPermission> wifiPermission({required bool asks}) => send(
    HostApi.wifiPermission(asks: asks),
    timeout: asks ? _untilUserAnswers : null,
  );

  Future<void> setAutostart(bool enabled) =>
      send(HostApi.autostartSet(enabled: enabled));

  Future<void> reportPendingRun({required bool running}) =>
      send(HostApi.runPending(running: running));

  Future<void> reportRun({
    required DateTime? startedAt,
    bool tunnelUp = false,
    int? startedWith,
    TunnelAddress? endpoint,
    TunnelPause? onDemand,
    bool? held,
  }) => send(
    HostApi.runObserved(
      startedAt: startedAt,
      tunnelUp: tunnelUp,
      startedWith: startedWith,
      endpoint: endpoint,
      paused: onDemand?.paused ?? false,
      network: switch (onDemand?.network) {
        (:final kind, :final ssid) => CurrentNetwork(
          kind: NetworkKind.fromJson(kind),
          ssid: ssid,
        ),
        null => null,
      },
      resumed: onDemand?.resumed ?? false,
      held: held,
    ),
  );

  Future<void> reportNetwork(TunnelBelow? network) => send(
    HostApi.runNetwork(
      kind: switch (network) {
        null => null,
        final below => NetworkKind.fromJson(below.kind),
      },
      ssid: network?.ssid,
    ),
  );

  Future<void> answerPassword(int number, String? password) =>
      tell('run.password', {'number': number, 'password': password});

  Future<MitmCertificate> makeCa() => ask(
    'mitm.make_ca',
    const {},
    (json) =>
        MitmCertificate.fromJson((json! as JsonMap)['certificate'] as JsonMap),
  );

  /// The CA the system was found to trust, null for none.
  Future<void> foundTrusted(String? fingerprint) =>
      send(HostApi.trustFound(fingerprint: fingerprint));

  /// For the Core of an extension, which reads a new MITM CA only when told to.
  Future<void> readCa() => send(HostApi.runReadCa());

  Future<CarriedConfig> composeConfig() => ask('run.compose', const {}, (json) {
    final {
      'number': number as int,
      'apply': apply as JsonMap,
      'options': options,
      'pausesHere': pausesHere as bool,
    } = json! as JsonMap;
    return (
      number: number,
      apply: apply,
      options: _vpnOptionsOf(options),
      pausesHere: pausesHere,
    );
  });

  Future<String> previewConfig(int profileId) =>
      send(HostApi.runPreview(profile: profileId));

  /// What the profile has before anything is patched into it.
  Future<ProfilePreview> profileOutbounds(int profileId) =>
      send(HostApi.runOutbounds(profile: profileId));

  Future<List<Landing>> landings(int profileId) =>
      send(HostApi.runLandings(profile: profileId));

  Future<LandingChoices> landingChoices(int profileId) =>
      send(HostApi.runLandingChoices(profile: profileId));

  Future<ProfilePreview> dialTargets(int profileId) =>
      send(HostApi.runDialTargets(profile: profileId));

  /// Refuses what the Core would not read as a config. [file] is in `temp/`.
  Future<void> checkConfig(String file) =>
      send(HostApi.resourcesCheckConfig(file: file));

  /// As [checkConfig], and first makes a config of an age file or of a list of
  /// share links, in its place.
  Future<void> makeConfig(String file, String ageSecretKey) =>
      send(HostApi.resourcesMakeConfig(file: file, key: ageSecretKey));

  Future<void> addSubscription(Profile profile) => send(
    HostApi.resourcesAdd(NewResourceSubscription(row: profileRow(profile))),
  );

  /// [file] in `temp/` is the text of one without a URL.
  Future<void> addModule(MitmModule module, {String? file}) => send(
    HostApi.resourcesAdd(
      NewResourceModule(row: mitmModuleRow(module), file: file),
    ),
  );

  Future<void> addRuleSet(ClashProvider ruleSet, {String? file}) => send(
    HostApi.resourcesAdd(
      NewResourceRuleSet(row: ruleSetRow(ruleSet), file: file),
    ),
  );

  /// Updates the set that has the URL already.
  Future<void> addIconSet(
    IconSet iconSet, {
    required String fallback,
    String? file,
  }) => send(
    HostApi.resourcesAdd(
      NewResourceIconSet(
        row: iconSetRow(iconSet),
        file: file,
        fallback: fallback,
      ),
    ),
  );

  Future<void> moveResource(
    Resource resource,
    String url, {
    String? name,
    String? userAgent,
  }) => send(
    HostApi.resourcesMove(
      item: resource,
      url: url,
      name: name,
      userAgent: userAgent,
    ),
  );

  Future<void> rewriteRuleSet(int id, String file, {String? name}) =>
      send(HostApi.resourcesRewriteRuleSet(id: id, file: file, name: name));

  Future<void> updateResource(Resource resource) =>
      send(HostApi.resourcesUpdate(resource));

  Future<void> updateProvider(String name, ProviderKind kind) =>
      send(HostApi.resourcesUpdateProvider(name: name, type: kind));

  Future<void> sideLoadProvider(String name, ProviderKind kind, String data) =>
      send(HostApi.resourcesSideLoad(name: name, type: kind, data: data));

  /// Downloads again what the module refers to, or only the file at [url].
  Future<void> refetchModule(int id, {String? url}) =>
      send(HostApi.resourcesRefetch(module: id, url: url));

  Future<Uint8List> readUrl(String url) async {
    final file = File(await send(HostApi.resourcesRead(url: url)));
    try {
      return await file.readAsBytes();
    } finally {
      await file.safeDelete();
    }
  }

  Future<String> readTextUrl(String url) async =>
      utf8.decode(await readUrl(url), allowMalformed: true);

  /// Everything but the subscriptions.
  Future<List<UpdateFailure>> updateResources() =>
      send(HostApi.resourcesUpdateAll());

  Future<List<UpdateFailure>> updateSubscriptions() =>
      send(HostApi.resourcesUpdateProfiles());
}
