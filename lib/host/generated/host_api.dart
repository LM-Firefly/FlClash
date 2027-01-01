// Generated from the types of `services/host` by its test `the_app_knows_the_interface`, which
// writes this again with `UPDATE_STATE_SAMPLES=1`. Do not edit.
// dart format off

import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:fl_clash/core/api/dto.dart';
import 'package:fl_clash/core/api/errors.dart';
import 'package:fl_clash/host/host_cache.dart';
import 'package:fl_clash/host/host_client.dart';

const _deep = DeepCollectionEquality();

Object? _given(JsonMap json, String key) =>
    json.containsKey(key) ? json[key] : throw FormatException('no $key');

final appUpdateTopic = HostTopic<AppUpdate>('app_update', AppUpdate.fromJson);

final webDavTopic = HostTopic<WebDavStatus>('web_dav', WebDavStatus.fromJson);

final mcpFaultTopic = HostTopic<McpFault?>('mcp_fault', (json) => switch (json) { null => null, final it => McpFault.fromJson(it) });

final mcpHandedTopic = HostTopic<String?>('mcp_handed', (json) => json as String?);

final probesTopic = HostTopic<Probes>('probes', Probes.fromJson);

final autostartTopic = HostTopic<bool?>('autostart', (json) => json as bool?);

final hotkeysTopic = HostTopic<Map<String, String>>('hotkeys', (json) => (json as JsonMap).map((key, it) => MapEntry(key, it as String)));

final networkTopic = HostTopic<NetworkReport?>('network', (json) => switch (json) { null => null, final it => NetworkReport.fromJson(it) });

final runTopic = HostTopic<RunStatus>('run', RunStatus.fromJson);

final noticesTopic = HostTopic<List<RunNotice>>('notices', (json) => [for (final it in json as List) RunNotice.fromJson(it)]);

final passwordTopic = HostTopic<PasswordRequest?>('password', (json) => switch (json) { null => null, final it => PasswordRequest.fromJson(it) });

final rememberedTopic = HostTopic<Map<String, String>>('remembered', (json) => (json as JsonMap).map((key, it) => MapEntry(key, it as String)));

final updatingTopic = HostTopic<List<String>>('updating', (json) => [for (final it in json as List) it as String]);

final updateFailuresTopic = HostTopic<List<UpdateFailure>>('update_failures', (json) => [for (final it in json as List) UpdateFailure.fromJson(it)]);

final HostStream<void, WindowRequest> uiWatch =
    (method: 'ui.watch', snapshot: (_) {}, event: WindowRequest.fromJson);

final HostStream<List<DelayTestChange>, DelayTestChange> delaysWatch =
    (method: 'delays.watch', snapshot: (json) => [for (final it in json as List) DelayTestChange.fromJson(it)], event: DelayTestChange.fromJson);

abstract final class HostApi {
  static HostCall<void> uiAgain() =>
      (method: 'ui.again', params: const {}, decode: (_) {});

  static HostCall<void> uiFocused({required bool focused}) =>
      (method: 'ui.focused', params: {'focused': focused}, decode: (_) {});

  static HostCall<void> uiKeep(JsonMap given) =>
      (method: 'ui.keep', params: given, decode: (_) {});

  static HostCall<void> uiLanguage({required String language}) =>
      (method: 'ui.language', params: {'language': language}, decode: (_) {});

  static HostCall<void> uiOpen() =>
      (method: 'ui.open', params: const {}, decode: (_) {});

  static HostCall<void> uiShown({required bool shown}) =>
      (method: 'ui.shown', params: {'shown': shown}, decode: (_) {});

  static HostCall<void> uiStay() =>
      (method: 'ui.stay', params: const {}, decode: (_) {});

  static HostCall<Left> uiTake() =>
      (method: 'ui.take', params: const {}, decode: Left.fromJson);

  static HostCall<void> appUpdateCancel() =>
      (method: 'app_update.cancel', params: const {}, decode: (_) {});

  static HostCall<UpdateFound> appUpdateCheck({String? installed}) =>
      (method: 'app_update.check', params: {'installed': ?installed}, decode: UpdateFound.fromJson);

  static HostCall<void> appUpdateDismiss() =>
      (method: 'app_update.dismiss', params: const {}, decode: (_) {});

  static HostCall<void> appUpdateDownload({required String tag}) =>
      (method: 'app_update.download', params: {'tag': tag}, decode: (_) {});

  static HostCall<UpdateInstall> appUpdateInstall({int? pid}) =>
      (method: 'app_update.install', params: {'pid': ?pid}, decode: UpdateInstall.fromJson);

  static HostCall<void> backupCancel() =>
      (method: 'backup.cancel', params: const {}, decode: (_) {});

  static HostCall<BackupsDeleted> backupDelete({required List<String> names}) =>
      (method: 'backup.delete', params: {'names': names}, decode: BackupsDeleted.fromJson);

  static HostCall<RestoredBackup> backupDownload({required String name, required bool all}) =>
      (method: 'backup.download', params: {'name': name, 'all': all}, decode: RestoredBackup.fromJson);

  static HostCall<void> backupList({bool? quiet}) =>
      (method: 'backup.list', params: {'quiet': ?quiet}, decode: (_) {});

  static HostCall<String> backupPack() =>
      (method: 'backup.pack', params: const {}, decode: (json) => json as String);

  static HostCall<void> backupSignIn({required DavAccount account}) =>
      (method: 'backup.sign_in', params: {'account': account.toJson()}, decode: (_) {});

  static HostCall<RestoredBackup> backupUnpack({required String file, required bool all}) =>
      (method: 'backup.unpack', params: {'file': file, 'all': all}, decode: RestoredBackup.fromJson);

  static HostCall<void> backupUpload() =>
      (method: 'backup.upload', params: const {}, decode: (_) {});

  static HostCall<RestoredBackup> stateRestore({required String from, required RestoreSource source}) =>
      (method: 'state.restore', params: {'from': from, 'source': source.toJson()}, decode: RestoredBackup.fromJson);

  static HostCall<CliInstall> cliCheck() =>
      (method: 'cli.check', params: const {}, decode: CliInstall.fromJson);

  static HostCall<CliInstall> cliInstall() =>
      (method: 'cli.install', params: const {}, decode: CliInstall.fromJson);

  static HostCall<CliInstall> cliRemove() =>
      (method: 'cli.remove', params: const {}, decode: CliInstall.fromJson);

  static HostCall<void> delaysTest({required List<DelayTestBatch> batches, required bool queued}) =>
      (method: 'delays.test', params: {'batches': [for (final it in batches) it.toJson()], 'queued': queued}, decode: (_) {});

  static HostCall<CachedIcon> iconsGet({required String url}) =>
      (method: 'icons.get', params: {'url': url}, decode: CachedIcon.fromJson);

  static HostCall<String?> iconsRefresh({required String url}) =>
      (method: 'icons.refresh', params: {'url': url}, decode: (json) => json as String?);

  static HostCall<void> resourcesAdd(NewResource given) =>
      (method: 'resources.add', params: given.toJson(), decode: (_) {});

  static HostCall<void> resourcesCheckConfig({required String file}) =>
      (method: 'resources.check_config', params: {'file': file}, decode: (_) {});

  static HostCall<void> resourcesMakeConfig({required String file, required String key}) =>
      (method: 'resources.make_config', params: {'file': file, 'key': key}, decode: (_) {});

  static HostCall<void> resourcesMove({required Resource item, required String url, String? name, String? userAgent}) =>
      (method: 'resources.move', params: {'item': item.toJson(), 'url': url, 'name': ?name, 'userAgent': ?userAgent}, decode: (_) {});

  static HostCall<String> resourcesRead({required String url}) =>
      (method: 'resources.read', params: {'url': url}, decode: (json) => json as String);

  static HostCall<void> resourcesRefetch({required int module, String? url}) =>
      (method: 'resources.refetch', params: {'module': module, 'url': ?url}, decode: (_) {});

  static HostCall<void> resourcesRewriteRuleSet({required int id, required String file, String? name}) =>
      (method: 'resources.rewrite_rule_set', params: {'id': id, 'file': file, 'name': ?name}, decode: (_) {});

  static HostCall<void> resourcesSideLoad({required String name, ProviderKind? type, required String data}) =>
      (method: 'resources.side_load', params: {'name': name, 'type': ?switch (type) { null => null, final it => it.toJson() }, 'data': data}, decode: (_) {});

  static HostCall<void> resourcesUpdate(Resource given) =>
      (method: 'resources.update', params: given.toJson(), decode: (_) {});

  static HostCall<List<UpdateFailure>> resourcesUpdateAll() =>
      (method: 'resources.update_all', params: const {}, decode: (json) => [for (final it in json as List) UpdateFailure.fromJson(it)]);

  static HostCall<List<UpdateFailure>> resourcesUpdateProfiles() =>
      (method: 'resources.update_profiles', params: const {}, decode: (json) => [for (final it in json as List) UpdateFailure.fromJson(it)]);

  static HostCall<void> resourcesUpdateProvider({required String name, ProviderKind? type}) =>
      (method: 'resources.update_provider', params: {'name': name, 'type': ?switch (type) { null => null, final it => it.toJson() }}, decode: (_) {});

  static HostCall<Object?> dialersList({required int profile}) =>
      (method: 'dialers.list', params: {'profile': profile}, decode: (json) => json);

  static HostCall<Object?> dialersSet({required int profile, required int proxy, String? target}) =>
      (method: 'dialers.set', params: {'profile': profile, 'proxy': proxy, 'target': ?target}, decode: (json) => json);

  static HostCall<Object?> groupsCount({required int profile}) =>
      (method: 'groups.count', params: {'profile': profile}, decode: (json) => json);

  static HostCall<Object?> groupsDelete({required int profile, required List<int> ids}) =>
      (method: 'groups.delete', params: {'profile': profile, 'ids': ids}, decode: (json) => json);

  static HostCall<Object?> groupsInsert({required int profile, required List<RowRun> runs}) =>
      (method: 'groups.insert', params: {'profile': profile, 'runs': [for (final it in runs) it.toJson()]}, decode: (json) => json);

  static HostCall<Object?> groupsList({required int profile}) =>
      (method: 'groups.list', params: {'profile': profile}, decode: (json) => json);

  static HostCall<Object?> groupsMove({required int id, int? after}) =>
      (method: 'groups.move', params: {'id': id, 'after': ?after}, decode: (json) => json);

  static HostCall<Object?> groupsNames({int? except}) =>
      (method: 'groups.names', params: {'except': ?except}, decode: (json) => json);

  static HostCall<Object?> groupsUpdate({required int id, Map<String, Object?>? expect, Map<String, Object?>? set, List<String>? unset, String? file}) =>
      (method: 'groups.update', params: {'id': id, 'expect': ?expect, 'set': ?set, 'unset': ?unset, 'file': ?file}, decode: (json) => json);

  static HostCall<Object?> groupsUsers({required String name}) =>
      (method: 'groups.users', params: {'name': name}, decode: (json) => json);

  static HostCall<Object?> iconSetsDelete({required int id}) =>
      (method: 'icon_sets.delete', params: {'id': id}, decode: (json) => json);

  static HostCall<Object?> iconSetsList() =>
      (method: 'icon_sets.list', params: const {}, decode: (json) => json);

  static HostCall<Object?> iconSetsReorder({required List<int> ids}) =>
      (method: 'icon_sets.reorder', params: {'ids': ids}, decode: (json) => json);

  static HostCall<Object?> iconSetsUpdate({required int id, Map<String, Object?>? expect, Map<String, Object?>? set, List<String>? unset, String? file}) =>
      (method: 'icon_sets.update', params: {'id': id, 'expect': ?expect, 'set': ?set, 'unset': ?unset, 'file': ?file}, decode: (json) => json);

  static HostCall<Object?> iconsFind({required String text}) =>
      (method: 'icons.find', params: {'text': text}, decode: (json) => json);

  static HostCall<Object?> iconsForget({required String url}) =>
      (method: 'icons.forget', params: {'url': url}, decode: (json) => json);

  static HostCall<Object?> modulesAttach({required int id, Map<String, Object?>? expect, required String key, required String name, required String file}) =>
      (method: 'modules.attach', params: {'id': id, 'expect': ?expect, 'key': key, 'name': name, 'file': file}, decode: (json) => json);

  static HostCall<Object?> modulesCreate({required Map<String, Object?> row, String? file, required ModuleRead read, bool? first}) =>
      (method: 'modules.create', params: {'row': row, 'file': ?file, 'read': read.toJson(), 'first': ?first}, decode: (json) => json);

  static HostCall<Object?> modulesDelete({required int id}) =>
      (method: 'modules.delete', params: {'id': id}, decode: (json) => json);

  static HostCall<Object?> modulesList() =>
      (method: 'modules.list', params: const {}, decode: (json) => json);

  static HostCall<Object?> modulesReorder({required List<int> ids}) =>
      (method: 'modules.reorder', params: {'ids': ids}, decode: (json) => json);

  static HostCall<Object?> modulesUpdate({required int id, Map<String, Object?>? expect, Map<String, Object?>? set, List<String>? unset, String? file, ModuleRead? read}) =>
      (method: 'modules.update', params: {'id': id, 'expect': ?expect, 'set': ?set, 'unset': ?unset, 'file': ?file, 'read': ?switch (read) { null => null, final it => it.toJson() }}, decode: (json) => json);

  static HostCall<Object?> overridesNames({Object? overrides}) =>
      (method: 'overrides.names', params: {'overrides': overrides}, decode: (json) => json);

  static HostCall<Object?> profilesCreate({required Map<String, Object?> row, String? file}) =>
      (method: 'profiles.create', params: {'row': row, 'file': ?file}, decode: (json) => json);

  static HostCall<Object?> profilesDelete({required int id}) =>
      (method: 'profiles.delete', params: {'id': id}, decode: (json) => json);

  static HostCall<Object?> profilesImport({required int profile, required Map<String, Object?> overrides, required Map<String, String> outboundNames, required Map<String, String> ruleSetNames, List<Map<String, Object?>>? groups, List<Map<String, Object?>>? rules, required List<Map<String, Object?>> subscriptions, required List<Map<String, Object?>> ruleSets, required List<Map<String, Object?>> proxies}) =>
      (method: 'profiles.import', params: {'profile': profile, 'overrides': overrides, 'outbound_names': outboundNames, 'rule_set_names': ruleSetNames, 'groups': ?groups, 'rules': ?rules, 'subscriptions': subscriptions, 'rule_sets': ruleSets, 'proxies': proxies}, decode: (json) => json);

  static HostCall<Object?> profilesReorder({required List<int> ids}) =>
      (method: 'profiles.reorder', params: {'ids': ids}, decode: (json) => json);

  static HostCall<Object?> profilesUpdate({required int id, Map<String, Object?>? expect, Map<String, Object?>? set, List<String>? unset, String? file}) =>
      (method: 'profiles.update', params: {'id': id, 'expect': ?expect, 'set': ?set, 'unset': ?unset, 'file': ?file}, decode: (json) => json);

  static HostCall<Object?> proxiesDelete({required List<int> ids}) =>
      (method: 'proxies.delete', params: {'ids': ids}, decode: (json) => json);

  static HostCall<Object?> proxiesInsert({required List<RowRun> runs}) =>
      (method: 'proxies.insert', params: {'runs': [for (final it in runs) it.toJson()]}, decode: (json) => json);

  static HostCall<Object?> proxiesList() =>
      (method: 'proxies.list', params: const {}, decode: (json) => json);

  static HostCall<Object?> proxiesMove({required int id, int? after}) =>
      (method: 'proxies.move', params: {'id': id, 'after': ?after}, decode: (json) => json);

  static HostCall<Object?> proxiesReplace({required List<Map<String, Object?>> rows}) =>
      (method: 'proxies.replace', params: {'rows': rows}, decode: (json) => json);

  static HostCall<Object?> proxiesUpdate({required int id, Map<String, Object?>? expect, Map<String, Object?>? set, List<String>? unset, String? file}) =>
      (method: 'proxies.update', params: {'id': id, 'expect': ?expect, 'set': ?set, 'unset': ?unset, 'file': ?file}, decode: (json) => json);

  static HostCall<Object?> proxiesUsers({required List<String> names}) =>
      (method: 'proxies.users', params: {'names': names}, decode: (json) => json);

  static HostCall<Object?> proxyProvidersDelete({required int profile, required String name}) =>
      (method: 'proxy_providers.delete', params: {'profile': profile, 'name': name}, decode: (json) => json);

  static HostCall<Object?> proxyProvidersSave({required int profile, String? from, required String name, required String source, required Map<String, Object?> options}) =>
      (method: 'proxy_providers.save', params: {'profile': profile, 'from': ?from, 'name': name, 'source': source, 'options': options}, decode: (json) => json);

  static HostCall<Object?> rememberedPut({required String key, required String value}) =>
      (method: 'remembered.put', params: {'key': key, 'value': value}, decode: (json) => json);

  static HostCall<Object?> ruleSetsCreate({required Map<String, Object?> row, String? file}) =>
      (method: 'rule_sets.create', params: {'row': row, 'file': ?file}, decode: (json) => json);

  static HostCall<Object?> ruleSetsDelete({required int id}) =>
      (method: 'rule_sets.delete', params: {'id': id}, decode: (json) => json);

  static HostCall<Object?> ruleSetsList() =>
      (method: 'rule_sets.list', params: const {}, decode: (json) => json);

  static HostCall<Object?> ruleSetsReorder({required List<int> ids}) =>
      (method: 'rule_sets.reorder', params: {'ids': ids}, decode: (json) => json);

  static HostCall<Object?> ruleSetsUpdate({required int id, Map<String, Object?>? expect, Map<String, Object?>? set, List<String>? unset, String? file}) =>
      (method: 'rule_sets.update', params: {'id': id, 'expect': ?expect, 'set': ?set, 'unset': ?unset, 'file': ?file}, decode: (json) => json);

  static HostCall<Object?> ruleSetsUsers({required String name}) =>
      (method: 'rule_sets.users', params: {'name': name}, decode: (json) => json);

  static HostCall<Object?> rulesAdded({required int profile}) =>
      (method: 'rules.added', params: {'profile': profile}, decode: (json) => json);

  static HostCall<Object?> rulesDelete({required List<int> ids}) =>
      (method: 'rules.delete', params: {'ids': ids}, decode: (json) => json);

  static HostCall<Object?> rulesDisable({required int profile, required int rule, required bool disabled}) =>
      (method: 'rules.disable', params: {'profile': profile, 'rule': rule, 'disabled': disabled}, decode: (json) => json);

  static HostCall<Object?> rulesDisabled({required int profile}) =>
      (method: 'rules.disabled', params: {'profile': profile}, decode: (json) => json);

  static HostCall<Object?> rulesInsert({int? profile, required List<RowRun> runs}) =>
      (method: 'rules.insert', params: {'profile': ?profile, 'runs': [for (final it in runs) it.toJson()]}, decode: (json) => json);

  static HostCall<Object?> rulesList({int? profile}) =>
      (method: 'rules.list', params: {'profile': ?profile}, decode: (json) => json);

  static HostCall<Object?> rulesMove({required int id, int? after}) =>
      (method: 'rules.move', params: {'id': id, 'after': ?after}, decode: (json) => json);

  static HostCall<Object?> rulesReplace({required int profile, required List<Map<String, Object?>> rows}) =>
      (method: 'rules.replace', params: {'profile': profile, 'rows': rows}, decode: (json) => json);

  static HostCall<Object?> rulesUpdate({required int id, Map<String, Object?>? expect, Map<String, Object?>? set, List<String>? unset, String? file}) =>
      (method: 'rules.update', params: {'id': id, 'expect': ?expect, 'set': ?set, 'unset': ?unset, 'file': ?file}, decode: (json) => json);

  static HostCall<Object?> scriptsCreate({required Map<String, Object?> row, String? file}) =>
      (method: 'scripts.create', params: {'row': row, 'file': ?file}, decode: (json) => json);

  static HostCall<Object?> scriptsDelete({required int id}) =>
      (method: 'scripts.delete', params: {'id': id}, decode: (json) => json);

  static HostCall<Object?> scriptsList() =>
      (method: 'scripts.list', params: const {}, decode: (json) => json);

  static HostCall<Object?> scriptsReorder({required List<int> ids}) =>
      (method: 'scripts.reorder', params: {'ids': ids}, decode: (json) => json);

  static HostCall<Object?> scriptsUpdate({required int id, Map<String, Object?>? expect, Map<String, Object?>? set, List<String>? unset, String? file}) =>
      (method: 'scripts.update', params: {'id': id, 'expect': ?expect, 'set': ?set, 'unset': ?unset, 'file': ?file}, decode: (json) => json);

  static HostCall<Object?> stateSweep() =>
      (method: 'state.sweep', params: const {}, decode: (json) => json);

  static HostCall<Object?> usageDays({required int from, required int to, UsageItem? within}) =>
      (method: 'usage.days', params: {'from': from, 'to': to, 'within': ?switch (within) { null => null, final it => it.toJson() }}, decode: (json) => json);

  static HostCall<Object?> usageHours({required int day}) =>
      (method: 'usage.hours', params: {'day': day}, decode: (json) => json);

  static HostCall<Object?> usageNameCount({required UsageDimension dimension, required int from, required int to}) =>
      (method: 'usage.name_count', params: {'dimension': dimension.toJson(), 'from': from, 'to': to}, decode: (json) => json);

  static HostCall<Object?> usageRanking({required UsageDimension dimension, required int from, required int to, UsageItem? within, List<String>? terms, int? limit, UsageOrder? order, bool? ascending}) =>
      (method: 'usage.ranking', params: {'dimension': dimension.toJson(), 'from': from, 'to': to, 'within': ?switch (within) { null => null, final it => it.toJson() }, 'terms': ?terms, 'limit': ?limit, 'order': ?switch (order) { null => null, final it => it.toJson() }, 'ascending': ?ascending}, decode: (json) => json);

  static HostCall<Object?> usageRecorded() =>
      (method: 'usage.recorded', params: const {}, decode: (json) => json);

  static HostCall<ProfilePreview> runDialTargets({required int profile}) =>
      (method: 'run.dial_targets', params: {'profile': profile}, decode: ProfilePreview.fromJson);

  static HostCall<LandingChoices> runLandingChoices({required int profile}) =>
      (method: 'run.landing_choices', params: {'profile': profile}, decode: LandingChoices.fromJson);

  static HostCall<List<Landing>> runLandings({required int profile}) =>
      (method: 'run.landings', params: {'profile': profile}, decode: (json) => [for (final it in json as List) Landing.fromJson(it)]);

  static HostCall<ProfilePreview> runOutbounds({required int profile}) =>
      (method: 'run.outbounds', params: {'profile': profile}, decode: ProfilePreview.fromJson);

  static HostCall<String> runPreview({required int profile}) =>
      (method: 'run.preview', params: {'profile': profile}, decode: (json) => json as String);

  static HostCall<void> probeRefresh({bool? shown, List<String>? services, List<String>? outbounds, List<String>? qualities}) =>
      (method: 'probe.refresh', params: {'shown': ?shown, 'services': ?services, 'outbounds': ?outbounds, 'qualities': ?qualities}, decode: (_) {});

  static HostCall<void> probeResumed() =>
      (method: 'probe.resumed', params: const {}, decode: (_) {});

  static HostCall<void> probeWatch({bool? shown, List<String>? services, List<String>? outbounds, List<String>? qualities}) =>
      (method: 'probe.watch', params: {'shown': ?shown, 'services': ?services, 'outbounds': ?outbounds, 'qualities': ?qualities}, decode: (_) {});

  static HostCall<void> autostartSet({required bool enabled}) =>
      (method: 'autostart.set', params: {'enabled': enabled}, decode: (_) {});

  static HostCall<void> runApply({bool? force}) =>
      (method: 'run.apply', params: {'force': ?force}, decode: (_) {});

  static HostCall<void> runApplyLater() =>
      (method: 'run.apply_later', params: const {}, decode: (_) {});

  static HostCall<void> runApplyOwn() =>
      (method: 'run.apply_own', params: const {}, decode: (_) {});

  static HostCall<void> runBegin({bool? afterCrash}) =>
      (method: 'run.begin', params: {'after_crash': ?afterCrash}, decode: (_) {});

  static HostCall<void> runNetwork({NetworkKind? kind, String? ssid}) =>
      (method: 'run.network', params: {'kind': ?switch (kind) { null => null, final it => it.toJson() }, 'ssid': ?ssid}, decode: (_) {});

  static HostCall<void> runObserved({DateTime? startedAt, bool? tunnelUp, int? startedWith, TunnelAddress? endpoint, bool? paused, CurrentNetwork? network, bool? resumed, bool? held}) =>
      (method: 'run.observed', params: {'startedAt': ?switch (startedAt) { null => null, final it => it.millisecondsSinceEpoch }, 'tunnelUp': ?tunnelUp, 'startedWith': ?startedWith, 'endpoint': ?switch (endpoint) { null => null, final it => it.toJson() }, 'paused': ?paused, 'network': ?switch (network) { null => null, final it => it.toJson() }, 'resumed': ?resumed, 'held': ?held}, decode: (_) {});

  static HostCall<void> runPending({required bool running}) =>
      (method: 'run.pending', params: {'running': running}, decode: (_) {});

  static HostCall<void> runPick({required int profile, required String group, required String proxy}) =>
      (method: 'run.pick', params: {'profile': profile, 'group': group, 'proxy': proxy}, decode: (_) {});

  static HostCall<void> runReadCa() =>
      (method: 'run.read_ca', params: const {}, decode: (_) {});

  static HostCall<void> runRenew() =>
      (method: 'run.renew', params: const {}, decode: (_) {});

  static HostCall<void> runRestart() =>
      (method: 'run.restart', params: const {}, decode: (_) {});

  static HostCall<void> runResume({required bool on}) =>
      (method: 'run.resume', params: {'on': on}, decode: (_) {});

  static HostCall<void> runRetryProxy() =>
      (method: 'run.retry_proxy', params: const {}, decode: (_) {});

  static HostCall<void> runRetryTun() =>
      (method: 'run.retry_tun', params: const {}, decode: (_) {});

  static HostCall<void> runStart({bool? quiet, String? trustedCa, Object? legacy}) =>
      (method: 'run.start', params: {'quiet': ?quiet, 'trusted_ca': ?trustedCa, 'legacy': ?legacy}, decode: (_) {});

  static HostCall<void> runStop() =>
      (method: 'run.stop', params: const {}, decode: (_) {});

  static HostCall<void> runToggle({bool? quiet, String? trustedCa, Object? legacy}) =>
      (method: 'run.toggle', params: {'quiet': ?quiet, 'trusted_ca': ?trustedCa, 'legacy': ?legacy}, decode: (_) {});

  static HostCall<void> runWifiPermission() =>
      (method: 'run.wifi_permission', params: const {}, decode: (_) {});

  static HostCall<void> trustFound({String? fingerprint}) =>
      (method: 'trust.found', params: {'fingerprint': ?fingerprint}, decode: (_) {});

  static HostCall<WifiSsidPermission> wifiPermission({required bool asks}) =>
      (method: 'wifi.permission', params: {'asks': asks}, decode: WifiSsidPermission.fromJson);

  static HostCall<void> usageCollect() =>
      (method: 'usage.collect', params: const {}, decode: (_) {});

  static HostCall<McpCalls> mcpCalls() =>
      (method: 'mcp.calls', params: const {}, decode: McpCalls.fromJson);

  static HostCall<void> usageImport({required List<String> files}) =>
      (method: 'usage.import', params: {'files': files}, decode: (_) {});

  static HostCall<TailnetChanged> tailnetChange({Object? seen, TailnetQuestion? agreed, required TailnetChangeWhat what}) =>
      (method: 'tailnet.change', params: {'seen': seen, 'agreed': ?switch (agreed) { null => null, final it => it.toJson() }, ...what.toJson()}, decode: TailnetChanged.fromJson);

  static HostCall<String> tailnetDefaultHostname() =>
      (method: 'tailnet.default_hostname', params: const {}, decode: (json) => json as String);

  static HostCall<void> tailnetLogin({required MeshLoginBy by}) =>
      (method: 'tailnet.login', params: {'by': by.toJson()}, decode: (_) {});

  static HostCall<void> tailnetLogout() =>
      (method: 'tailnet.logout', params: const {}, decode: (_) {});

  static HostCall<bool> tailnetSetExit({Object? seen, required List<Object?> node, ExitPeer? peer}) =>
      (method: 'tailnet.set_exit', params: {'seen': seen, 'node': node, 'peer': ?switch (peer) { null => null, final it => it.toJson() }}, decode: (json) => json as bool);

  static HostCall<TrustCheck> trustCheck() =>
      (method: 'trust.check', params: const {}, decode: TrustCheck.fromJson);

  static HostCall<TrustInstalled?> trustInstall() =>
      (method: 'trust.install', params: const {}, decode: (json) => switch (json) { null => null, final it => TrustInstalled.fromJson(it) });

  static HostCall<TrustRegenerated> trustRegenerate() =>
      (method: 'trust.regenerate', params: const {}, decode: TrustRegenerated.fromJson);

  static HostCall<TrustRemoval?> trustRemove() =>
      (method: 'trust.remove', params: const {}, decode: (json) => switch (json) { null => null, final it => TrustRemoval.fromJson(it) });
}

final class AppUpdate {
  /// Whether an update can take the place of this install.
  final bool installable;
  final AppUpdateFailure? failure;
  final AppUpdateState state;

  const AppUpdate({required this.installable, this.failure, required this.state});

  @override
  bool operator ==(Object other) =>
      other is AppUpdate && _deep.equals([other.installable, other.failure, other.state], [installable, failure, state]);

  @override
  int get hashCode => _deep.hash([installable, failure, state]);

  static final initial = AppUpdate.fromJson(json.decode('{"state":"idle","installable":false,"failure":null}'));

  factory AppUpdate.fromJson(Object? json) {
    final it = json! as JsonMap;
    return AppUpdate(installable: it['installable'] as bool, failure: switch (_given(it, 'failure')) { null => null, final it => AppUpdateFailure.fromJson(it) }, state: AppUpdateState.fromJson(it));
  }
}

final class AppUpdateFailure {
  final String tag;
  final CoreMethodException error;

  const AppUpdateFailure({required this.tag, required this.error});

  @override
  bool operator ==(Object other) =>
      other is AppUpdateFailure && _deep.equals([other.tag, other.error], [tag, error]);

  @override
  int get hashCode => _deep.hash([tag, error]);

  factory AppUpdateFailure.fromJson(Object? json) {
    final it = json! as JsonMap;
    return AppUpdateFailure(tag: it['tag'] as String, error: CoreMethodException.fromError(it['error'] as JsonMap));
  }
}

sealed class AppUpdateState {
  const AppUpdateState();

  factory AppUpdateState.fromJson(Object? json) => switch (json) {
    final JsonMap it when it['state'] == 'idle' => const AppUpdateStateIdle(),
    final JsonMap it when it['state'] == 'checking' => const AppUpdateStateChecking(),
    final JsonMap it when it['state'] == 'downloading' => AppUpdateStateDownloading(tag: it['tag'] as String, received: it['received'] as int, total: _given(it, 'total') as int?),
    final JsonMap it when it['state'] == 'ready' => AppUpdateStateReady(tag: it['tag'] as String),
    _ => throw FormatException('AppUpdateState: $json'),
  };
}

final class AppUpdateStateIdle extends AppUpdateState {
  const AppUpdateStateIdle();
}

final class AppUpdateStateChecking extends AppUpdateState {
  const AppUpdateStateChecking();
}

final class AppUpdateStateDownloading extends AppUpdateState {
  final String tag;
  final int received;
  /// Unknown until the server says it.
  final int? total;

  const AppUpdateStateDownloading({required this.tag, required this.received, this.total});

  @override
  bool operator ==(Object other) =>
      other is AppUpdateStateDownloading && _deep.equals([other.tag, other.received, other.total], [tag, received, total]);

  @override
  int get hashCode => _deep.hash([tag, received, total]);
}

final class AppUpdateStateReady extends AppUpdateState {
  final String tag;

  const AppUpdateStateReady({required this.tag});

  @override
  bool operator ==(Object other) =>
      other is AppUpdateStateReady && _deep.equals([other.tag], [tag]);

  @override
  int get hashCode => _deep.hash([tag]);
}

sealed class Applied {
  const Applied();

  factory Applied.fromJson(Object? json) => switch (json) {
    final JsonMap it when it['state'] == 'nothing' => const AppliedNothing(),
    final JsonMap it when it['state'] == 'unknown' => const AppliedUnknown(),
    final JsonMap it when it['state'] == 'fallback' => const AppliedFallback(),
    final JsonMap it when it['state'] == 'profile' => AppliedProfile(id: _given(it, 'id') as int?, summary: switch (_given(it, 'summary')) { null => null, final it => AppliedSummary.fromJson(it) }),
    _ => throw FormatException('Applied: $json'),
  };
}

final class AppliedNothing extends Applied {
  const AppliedNothing();
}

final class AppliedUnknown extends Applied {
  const AppliedUnknown();
}

final class AppliedFallback extends Applied {
  const AppliedFallback();
}

final class AppliedProfile extends Applied {
  final int? id;
  final AppliedSummary? summary;

  const AppliedProfile({this.id, this.summary});

  @override
  bool operator ==(Object other) =>
      other is AppliedProfile && _deep.equals([other.id, other.summary], [id, summary]);

  @override
  int get hashCode => _deep.hash([id, summary]);
}

/// How much of each the config has.
final class AppliedSummary {
  final int groups;
  final int proxies;
  final int rules;
  final bool mitm;

  const AppliedSummary({required this.groups, required this.proxies, required this.rules, required this.mitm});

  @override
  bool operator ==(Object other) =>
      other is AppliedSummary && _deep.equals([other.groups, other.proxies, other.rules, other.mitm], [groups, proxies, rules, mitm]);

  @override
  int get hashCode => _deep.hash([groups, proxies, rules, mitm]);

  factory AppliedSummary.fromJson(Object? json) {
    final it = json! as JsonMap;
    return AppliedSummary(groups: it['groups'] as int, proxies: it['proxies'] as int, rules: it['rules'] as int, mitm: it['mitm'] as bool);
  }
}

final class BackupFault {
  final bool isUpload;
  final CoreMethodException error;

  const BackupFault({required this.isUpload, required this.error});

  @override
  bool operator ==(Object other) =>
      other is BackupFault && _deep.equals([other.isUpload, other.error], [isUpload, error]);

  @override
  int get hashCode => _deep.hash([isUpload, error]);

  factory BackupFault.fromJson(Object? json) {
    final it = json! as JsonMap;
    return BackupFault(isUpload: it['is_upload'] as bool, error: CoreMethodException.fromError(it['error'] as JsonMap));
  }
}

final class BackupFile {
  final String name;
  final String? os;
  /// In milliseconds since 1970.
  final DateTime? time;
  final int? size;

  const BackupFile({required this.name, this.os, this.time, this.size});

  @override
  bool operator ==(Object other) =>
      other is BackupFile && _deep.equals([other.name, other.os, other.time, other.size], [name, os, time, size]);

  @override
  int get hashCode => _deep.hash([name, os, time, size]);

  factory BackupFile.fromJson(Object? json) {
    final it = json! as JsonMap;
    return BackupFile(name: it['name'] as String, os: _given(it, 'os') as String?, time: switch (_given(it, 'time')) { null => null, final it => DateTime.fromMillisecondsSinceEpoch(it as int) }, size: _given(it, 'size') as int?);
  }
}

final class BackupRestore {
  final bool isWriting;

  const BackupRestore({required this.isWriting});

  @override
  bool operator ==(Object other) =>
      other is BackupRestore && _deep.equals([other.isWriting], [isWriting]);

  @override
  int get hashCode => _deep.hash([isWriting]);

  factory BackupRestore.fromJson(Object? json) {
    final it = json! as JsonMap;
    return BackupRestore(isWriting: it['is_writing'] as bool);
  }
}

final class BackupUpload {
  /// None while it is packed.
  final TransferProgress? sent;

  const BackupUpload({this.sent});

  @override
  bool operator ==(Object other) =>
      other is BackupUpload && _deep.equals([other.sent], [sent]);

  @override
  int get hashCode => _deep.hash([sent]);

  factory BackupUpload.fromJson(Object? json) {
    final it = json! as JsonMap;
    return BackupUpload(sent: switch (_given(it, 'sent')) { null => null, final it => TransferProgress.fromJson(it) });
  }
}

final class BackupsDeleted {
  /// How many are still there, and why.
  final int left;
  final CoreMethodException? error;

  const BackupsDeleted({required this.left, this.error});

  @override
  bool operator ==(Object other) =>
      other is BackupsDeleted && _deep.equals([other.left, other.error], [left, error]);

  @override
  int get hashCode => _deep.hash([left, error]);

  factory BackupsDeleted.fromJson(Object? json) {
    final it = json! as JsonMap;
    return BackupsDeleted(left: it['left'] as int, error: switch (_given(it, 'error')) { null => null, final it => CoreMethodException.fromError(it as JsonMap) });
  }
}

final class CachedIcon {
  final String file;
  /// It can be shown, and `refresh` tells whether there is a newer one.
  final bool stale;

  const CachedIcon({required this.file, required this.stale});

  @override
  bool operator ==(Object other) =>
      other is CachedIcon && _deep.equals([other.file, other.stale], [file, stale]);

  @override
  int get hashCode => _deep.hash([file, stale]);

  factory CachedIcon.fromJson(Object? json) {
    final it = json! as JsonMap;
    return CachedIcon(file: it['file'] as String, stale: it['stale'] as bool);
  }
}

final class CliInstall {
  final CliState state;
  final String path;
  /// The session's PATH lacks that directory, though a shell may add it.
  final bool unlisted;

  const CliInstall({required this.state, required this.path, required this.unlisted});

  @override
  bool operator ==(Object other) =>
      other is CliInstall && _deep.equals([other.state, other.path, other.unlisted], [state, path, unlisted]);

  @override
  int get hashCode => _deep.hash([state, path, unlisted]);

  factory CliInstall.fromJson(Object? json) {
    final it = json! as JsonMap;
    return CliInstall(state: CliState.fromJson(it['state']), path: it['path'] as String, unlisted: it['unlisted'] as bool);
  }
}

enum CliState {
  absent('absent'), installed('installed'), packaged('packaged'), taken('taken');

  final String wire;

  const CliState(this.wire);

  factory CliState.fromJson(Object? json) => values.firstWhere(
    (value) => value.wire == json,
    orElse: () => throw FormatException('CliState: $json'),
  );

  String toJson() => wire;
}

enum CoreStatus {
  disconnected('disconnected'), connecting('connecting'), connected('connected');

  final String wire;

  const CoreStatus(this.wire);

  factory CoreStatus.fromJson(Object? json) => values.firstWhere(
    (value) => value.wire == json,
    orElse: () => throw FormatException('CoreStatus: $json'),
  );

  String toJson() => wire;
}

/// Below any VPN. A Wi-Fi without an `ssid` has a name that cannot be read.
final class CurrentNetwork {
  final NetworkKind kind;
  final String? ssid;

  const CurrentNetwork({required this.kind, this.ssid});

  @override
  bool operator ==(Object other) =>
      other is CurrentNetwork && _deep.equals([other.kind, other.ssid], [kind, ssid]);

  @override
  int get hashCode => _deep.hash([kind, ssid]);

  factory CurrentNetwork.fromJson(Object? json) {
    final it = json! as JsonMap;
    return CurrentNetwork(kind: NetworkKind.fromJson(it['kind']), ssid: _given(it, 'ssid') as String?);
  }

  JsonMap toJson() => {'kind': kind.toJson(), 'ssid': ssid};
}

/// As `davProps` is stored.
final class DavAccount {
  final String uri;
  final String user;
  final String password;
  final String fileName;

  const DavAccount({required this.uri, required this.user, required this.password, required this.fileName});

  @override
  bool operator ==(Object other) =>
      other is DavAccount && _deep.equals([other.uri, other.user, other.password, other.fileName], [uri, user, password, fileName]);

  @override
  int get hashCode => _deep.hash([uri, user, password, fileName]);

  JsonMap toJson() => {'uri': uri, 'user': user, 'password': password, 'fileName': fileName};
}

final class DelayTestBatch {
  final String url;
  final List<String> proxies;

  const DelayTestBatch({required this.url, required this.proxies});

  @override
  bool operator ==(Object other) =>
      other is DelayTestBatch && _deep.equals([other.url, other.proxies], [url, proxies]);

  @override
  int get hashCode => _deep.hash([url, proxies]);

  JsonMap toJson() => {'url': url, 'proxies': proxies};
}

sealed class DelayTestChange {
  const DelayTestChange();

  factory DelayTestChange.fromJson(Object? json) => switch (json) {
    final JsonMap it when it['state'] == 'queued' => DelayTestChangeQueued(url: it['url'] as String, proxies: [for (final it in it['proxies'] as List) it as String]),
    final JsonMap it when it['state'] == 'running' => DelayTestChangeRunning(url: it['url'] as String, proxy: it['proxy'] as String),
    final JsonMap it when it['state'] == 'done' => DelayTestChangeDone(url: it['url'] as String, proxy: it['proxy'] as String, delay: _given(it, 'delay') as int?),
    final JsonMap it when it['state'] == 'cleared' => const DelayTestChangeCleared(),
    final JsonMap it when it['state'] == 'settled' => const DelayTestChangeSettled(),
    _ => throw FormatException('DelayTestChange: $json'),
  };
}

final class DelayTestChangeQueued extends DelayTestChange {
  final String url;
  final List<String> proxies;

  const DelayTestChangeQueued({required this.url, required this.proxies});

  @override
  bool operator ==(Object other) =>
      other is DelayTestChangeQueued && _deep.equals([other.url, other.proxies], [url, proxies]);

  @override
  int get hashCode => _deep.hash([url, proxies]);
}

final class DelayTestChangeRunning extends DelayTestChange {
  final String url;
  final String proxy;

  const DelayTestChangeRunning({required this.url, required this.proxy});

  @override
  bool operator ==(Object other) =>
      other is DelayTestChangeRunning && _deep.equals([other.url, other.proxy], [url, proxy]);

  @override
  int get hashCode => _deep.hash([url, proxy]);
}

final class DelayTestChangeDone extends DelayTestChange {
  final String url;
  final String proxy;
  final int? delay;

  const DelayTestChangeDone({required this.url, required this.proxy, this.delay});

  @override
  bool operator ==(Object other) =>
      other is DelayTestChangeDone && _deep.equals([other.url, other.proxy, other.delay], [url, proxy, delay]);

  @override
  int get hashCode => _deep.hash([url, proxy, delay]);
}

final class DelayTestChangeCleared extends DelayTestChange {
  const DelayTestChangeCleared();
}

final class DelayTestChangeSettled extends DelayTestChange {
  const DelayTestChangeSettled();
}

final class ExitEntry {
  final ProbeState state;
  final IpInfo? found;

  const ExitEntry({required this.state, this.found});

  @override
  bool operator ==(Object other) =>
      other is ExitEntry && _deep.equals([other.state, other.found], [state, found]);

  @override
  int get hashCode => _deep.hash([state, found]);

  factory ExitEntry.fromJson(Object? json) {
    final it = json! as JsonMap;
    return ExitEntry(state: ProbeState.fromJson(it['state']), found: switch (_given(it, 'found')) { null => null, final it => IpInfo.fromJson(it) });
  }
}

final class ExitPeer {
  final String id;
  final String addr;

  const ExitPeer({required this.id, required this.addr});

  @override
  bool operator ==(Object other) =>
      other is ExitPeer && _deep.equals([other.id, other.addr], [id, addr]);

  @override
  int get hashCode => _deep.hash([id, addr]);

  JsonMap toJson() => {'id': id, 'addr': addr};
}

enum FaultReason {
  addressInUse('address_in_use'), addressNotAvailable('address_not_available'), permissionDenied('permission_denied'), other('other');

  final String wire;

  const FaultReason(this.wire);

  factory FaultReason.fromJson(Object? json) => values.firstWhere(
    (value) => value.wire == json,
    orElse: () => throw FormatException('FaultReason: $json'),
  );

  String toJson() => wire;
}

enum FaultService {
  mixed('mixed'), http('http'), socks('socks'), redir('redir'), tproxy('tproxy'), tun('tun'), dns('dns'), mesh('mesh'), listener('listener');

  final String wire;

  const FaultService(this.wire);

  factory FaultService.fromJson(Object? json) => values.firstWhere(
    (value) => value.wire == json,
    orElse: () => throw FormatException('FaultService: $json'),
  );

  String toJson() => wire;
}

final class GroupChoice {
  final String name;
  final String type;
  final List<String> proxies;
  /// With no filter to leave one out.
  final bool takesEveryProxy;

  const GroupChoice({required this.name, required this.type, required this.proxies, required this.takesEveryProxy});

  @override
  bool operator ==(Object other) =>
      other is GroupChoice && _deep.equals([other.name, other.type, other.proxies, other.takesEveryProxy], [name, type, proxies, takesEveryProxy]);

  @override
  int get hashCode => _deep.hash([name, type, proxies, takesEveryProxy]);

  factory GroupChoice.fromJson(Object? json) {
    final it = json! as JsonMap;
    return GroupChoice(name: it['name'] as String, type: it['type'] as String, proxies: [for (final it in it['proxies'] as List) it as String], takesEveryProxy: it['takesEveryProxy'] as bool);
  }
}

final class IpInfo {
  final String ip;
  final String countryCode;

  const IpInfo({required this.ip, required this.countryCode});

  @override
  bool operator ==(Object other) =>
      other is IpInfo && _deep.equals([other.ip, other.countryCode], [ip, countryCode]);

  @override
  int get hashCode => _deep.hash([ip, countryCode]);

  factory IpInfo.fromJson(Object? json) {
    final it = json! as JsonMap;
    return IpInfo(ip: it['ip'] as String, countryCode: it['countryCode'] as String);
  }
}

final class IpQuality {
  final String ip;
  final IpType type;
  final List<IpSourceReport> reports;
  final String? organization;
  final int? asn;

  const IpQuality({required this.ip, required this.type, required this.reports, this.organization, this.asn});

  @override
  bool operator ==(Object other) =>
      other is IpQuality && _deep.equals([other.ip, other.type, other.reports, other.organization, other.asn], [ip, type, reports, organization, asn]);

  @override
  int get hashCode => _deep.hash([ip, type, reports, organization, asn]);

  factory IpQuality.fromJson(Object? json) {
    final it = json! as JsonMap;
    return IpQuality(ip: it['ip'] as String, type: IpType.fromJson(it['type']), reports: [for (final it in it['reports'] as List) IpSourceReport.fromJson(it)], organization: _given(it, 'organization') as String?, asn: _given(it, 'asn') as int?);
  }
}

final class IpQualityCheck {
  /// Stays while it is asked for again, and when that fails.
  final IpQuality? quality;
  final IpQualityCheckState state;

  const IpQualityCheck({this.quality, required this.state});

  @override
  bool operator ==(Object other) =>
      other is IpQualityCheck && _deep.equals([other.quality, other.state], [quality, state]);

  @override
  int get hashCode => _deep.hash([quality, state]);

  factory IpQualityCheck.fromJson(Object? json) {
    final it = json! as JsonMap;
    return IpQualityCheck(quality: switch (_given(it, 'quality')) { null => null, final it => IpQuality.fromJson(it) }, state: IpQualityCheckState.fromJson(it));
  }
}

sealed class IpQualityCheckState {
  const IpQualityCheckState();

  factory IpQualityCheckState.fromJson(Object? json) => switch (json) {
    final JsonMap it when it['state'] == 'asking' => const IpQualityCheckStateAsking(),
    final JsonMap it when it['state'] == 'found' => const IpQualityCheckStateFound(),
    final JsonMap it when it['state'] == 'failed' => IpQualityCheckStateFailed(failures: [for (final it in it['failures'] as List) IpQualityFailure.fromJson(it)]),
    _ => throw FormatException('IpQualityCheckState: $json'),
  };
}

final class IpQualityCheckStateAsking extends IpQualityCheckState {
  const IpQualityCheckStateAsking();
}

final class IpQualityCheckStateFound extends IpQualityCheckState {
  const IpQualityCheckStateFound();
}

final class IpQualityCheckStateFailed extends IpQualityCheckState {
  final List<IpQualityFailure> failures;

  const IpQualityCheckStateFailed({required this.failures});

  @override
  bool operator ==(Object other) =>
      other is IpQualityCheckStateFailed && _deep.equals([other.failures], [failures]);

  @override
  int get hashCode => _deep.hash([failures]);
}

final class IpQualityFailure {
  final IpQualitySource source;
  final IpQualitySourceStatus status;

  const IpQualityFailure({required this.source, required this.status});

  @override
  bool operator ==(Object other) =>
      other is IpQualityFailure && _deep.equals([other.source, other.status], [source, status]);

  @override
  int get hashCode => _deep.hash([source, status]);

  factory IpQualityFailure.fromJson(Object? json) {
    final it = json! as JsonMap;
    return IpQualityFailure(source: IpQualitySource.fromJson(it['source']), status: IpQualitySourceStatus.fromJson(it['status']));
  }
}

enum IpQualitySource {
  identMe('identMe'), ipApiCom('ipApiCom'), ipQuery('ipQuery'), ipLocate('ipLocate'), proxyCheck('proxyCheck'), ipApiIs('ipApiIs');

  final String wire;

  const IpQualitySource(this.wire);

  factory IpQualitySource.fromJson(Object? json) => values.firstWhere(
    (value) => value.wire == json,
    orElse: () => throw FormatException('IpQualitySource: $json'),
  );

  String toJson() => wire;
}

enum IpQualitySourceStatus {
  noType('noType'), timeout('timeout'), rateLimited('rateLimited'), failed('failed'), ipMismatch('ipMismatch');

  final String wire;

  const IpQualitySourceStatus(this.wire);

  factory IpQualitySourceStatus.fromJson(Object? json) => values.firstWhere(
    (value) => value.wire == json,
    orElse: () => throw FormatException('IpQualitySourceStatus: $json'),
  );

  String toJson() => wire;
}

/// None is a flag the source does not report, which is not the same as clear.
final class IpSourceReport {
  final IpQualitySource source;
  final bool? vpn;
  final bool? proxy;
  final bool? tor;
  final bool? abuser;

  const IpSourceReport({required this.source, this.vpn, this.proxy, this.tor, this.abuser});

  @override
  bool operator ==(Object other) =>
      other is IpSourceReport && _deep.equals([other.source, other.vpn, other.proxy, other.tor, other.abuser], [source, vpn, proxy, tor, abuser]);

  @override
  int get hashCode => _deep.hash([source, vpn, proxy, tor, abuser]);

  factory IpSourceReport.fromJson(Object? json) {
    final it = json! as JsonMap;
    return IpSourceReport(source: IpQualitySource.fromJson(it['source']), vpn: _given(it, 'vpn') as bool?, proxy: _given(it, 'proxy') as bool?, tor: _given(it, 'tor') as bool?, abuser: _given(it, 'abuser') as bool?);
  }
}

enum IpType {
  residential('residential'), mobile('mobile'), business('business'), hosting('hosting');

  final String wire;

  const IpType(this.wire);

  factory IpType.fromJson(Object? json) => values.firstWhere(
    (value) => value.wire == json,
    orElse: () => throw FormatException('IpType: $json'),
  );

  String toJson() => wire;
}

enum Lacking {
  ruleSet('rule_set'), subRule('sub_rule');

  final String wire;

  const Lacking(this.wire);

  factory Lacking.fromJson(Object? json) => values.firstWhere(
    (value) => value.wire == json,
    orElse: () => throw FormatException('Lacking: $json'),
  );

  String toJson() => wire;
}

/// One link: what a flow leaves by first, then what the site sees.
final class Landing {
  final String front;
  final String exit;
  final LinkKind kind;
  /// What the Core lists the whole path under, or would were it not cut.
  final String path;
  final Moved? moved;
  final LandingFault? frontFault;
  final LandingFault? exitFault;
  final List<String> withoutUdp;

  const Landing({required this.front, required this.exit, required this.kind, required this.path, this.moved, this.frontFault, this.exitFault, required this.withoutUdp});

  @override
  bool operator ==(Object other) =>
      other is Landing && _deep.equals([other.front, other.exit, other.kind, other.path, other.moved, other.frontFault, other.exitFault, other.withoutUdp], [front, exit, kind, path, moved, frontFault, exitFault, withoutUdp]);

  @override
  int get hashCode => _deep.hash([front, exit, kind, path, moved, frontFault, exitFault, withoutUdp]);

  factory Landing.fromJson(Object? json) {
    final it = json! as JsonMap;
    return Landing(front: it['front'] as String, exit: it['exit'] as String, kind: LinkKind.fromJson(it['kind']), path: it['path'] as String, moved: switch (it['moved']) { null => null, final it => Moved.fromJson(it) }, frontFault: switch (it['frontFault']) { null => null, final it => LandingFault.fromJson(it) }, exitFault: switch (it['exitFault']) { null => null, final it => LandingFault.fromJson(it) }, withoutUdp: [for (final it in it['withoutUdp'] as List) it as String]);
  }
}

final class LandingChoices {
  final List<ProxyChoice> proxies;
  final List<GroupChoice> proxyGroups;
  /// The app's own that cannot go out through another, as `is_unfit` says of the profile's.
  final List<int> unfit;

  const LandingChoices({required this.proxies, required this.proxyGroups, required this.unfit});

  @override
  bool operator ==(Object other) =>
      other is LandingChoices && _deep.equals([other.proxies, other.proxyGroups, other.unfit], [proxies, proxyGroups, unfit]);

  @override
  int get hashCode => _deep.hash([proxies, proxyGroups, unfit]);

  factory LandingChoices.fromJson(Object? json) {
    final it = json! as JsonMap;
    return LandingChoices(proxies: [for (final it in it['proxies'] as List) ProxyChoice.fromJson(it)], proxyGroups: [for (final it in it['proxyGroups'] as List) GroupChoice.fromJson(it)], unfit: [for (final it in it['unfit'] as List) it as int]);
  }
}

enum LandingFault {
  unreadable('unreadable'), rulesStuck('rulesStuck'), loops('loops'), deleted('deleted'), gone('gone'), cannotFollow('cannotFollow');

  final String wire;

  const LandingFault(this.wire);

  factory LandingFault.fromJson(Object? json) => values.firstWhere(
    (value) => value.wire == json,
    orElse: () => throw FormatException('LandingFault: $json'),
  );

  String toJson() => wire;
}

final class Left {
  final Object? page;
  final WindowRequest? asked;
  final int? untold;
  /// No other app has asked since the host started.
  final bool first;

  const Left({this.page, this.asked, this.untold, required this.first});

  @override
  bool operator ==(Object other) =>
      other is Left && _deep.equals([other.page, other.asked, other.untold, other.first], [page, asked, untold, first]);

  @override
  int get hashCode => _deep.hash([page, asked, untold, first]);

  factory Left.fromJson(Object? json) {
    final it = json! as JsonMap;
    return Left(page: _given(it, 'page'), asked: switch (_given(it, 'asked')) { null => null, final it => WindowRequest.fromJson(it) }, untold: _given(it, 'untold') as int?, first: it['first'] as bool);
  }
}

enum LinkKind {
  group('group'), front('front'), exit('exit');

  final String wire;

  const LinkKind(this.wire);

  factory LinkKind.fromJson(Object? json) => values.firstWhere(
    (value) => value.wire == json,
    orElse: () => throw FormatException('LinkKind: $json'),
  );

  String toJson() => wire;
}

final class McpCaller {
  final String client;
  final String ip;
  final String tool;
  final int calls;
  final int failures;

  const McpCaller({required this.client, required this.ip, required this.tool, required this.calls, required this.failures});

  @override
  bool operator ==(Object other) =>
      other is McpCaller && _deep.equals([other.client, other.ip, other.tool, other.calls, other.failures], [client, ip, tool, calls, failures]);

  @override
  int get hashCode => _deep.hash([client, ip, tool, calls, failures]);

  factory McpCaller.fromJson(Object? json) {
    final it = json! as JsonMap;
    return McpCaller(client: it['client'] as String, ip: it['ip'] as String, tool: it['tool'] as String, calls: it['calls'] as int, failures: it['failures'] as int);
  }
}

final class McpCalls {
  /// The most used first. A name or an address may be empty.
  final List<McpCaller> callers;
  final List<McpHour> today;
  /// Who came with a wrong token.
  final List<McpStranger> strangers;

  const McpCalls({required this.callers, required this.today, required this.strangers});

  @override
  bool operator ==(Object other) =>
      other is McpCalls && _deep.equals([other.callers, other.today, other.strangers], [callers, today, strangers]);

  @override
  int get hashCode => _deep.hash([callers, today, strangers]);

  factory McpCalls.fromJson(Object? json) {
    final it = json! as JsonMap;
    return McpCalls(callers: [for (final it in it['callers'] as List) McpCaller.fromJson(it)], today: [for (final it in it['today'] as List) McpHour.fromJson(it)], strangers: [for (final it in it['strangers'] as List) McpStranger.fromJson(it)]);
  }
}

/// How a call came out, by which it is counted.
enum McpEnded {
  well('well'), off('off'), arguments('arguments'), refused('refused'), stale('stale'), late('late'), other('other');

  final String wire;

  const McpEnded(this.wire);

  factory McpEnded.fromJson(Object? json) => values.firstWhere(
    (value) => value.wire == json,
    orElse: () => throw FormatException('McpEnded: $json'),
  );

  String toJson() => wire;
}

enum McpFault {
  portTaken('port_taken'), other('other');

  final String wire;

  const McpFault(this.wire);

  factory McpFault.fromJson(Object? json) => values.firstWhere(
    (value) => value.wire == json,
    orElse: () => throw FormatException('McpFault: $json'),
  );

  String toJson() => wire;
}

final class McpHour {
  final int hour;
  final String tool;
  final McpEnded ended;
  final int calls;
  final int millis;
  final int longest;

  const McpHour({required this.hour, required this.tool, required this.ended, required this.calls, required this.millis, required this.longest});

  @override
  bool operator ==(Object other) =>
      other is McpHour && _deep.equals([other.hour, other.tool, other.ended, other.calls, other.millis, other.longest], [hour, tool, ended, calls, millis, longest]);

  @override
  int get hashCode => _deep.hash([hour, tool, ended, calls, millis, longest]);

  factory McpHour.fromJson(Object? json) {
    final it = json! as JsonMap;
    return McpHour(hour: it['hour'] as int, tool: it['tool'] as String, ended: McpEnded.fromJson(it['ended']), calls: it['calls'] as int, millis: it['millis'] as int, longest: it['longest'] as int);
  }
}

final class McpStranger {
  final String ip;
  final int calls;

  const McpStranger({required this.ip, required this.calls});

  @override
  bool operator ==(Object other) =>
      other is McpStranger && _deep.equals([other.ip, other.calls], [ip, calls]);

  @override
  int get hashCode => _deep.hash([ip, calls]);

  factory McpStranger.fromJson(Object? json) {
    final it = json! as JsonMap;
    return McpStranger(ip: it['ip'] as String, calls: it['calls'] as int);
  }
}

/// What `mesh.login` signs in with.
enum MeshLoginBy {
  link('link'), authKey('authKey');

  final String wire;

  const MeshLoginBy(this.wire);

  factory MeshLoginBy.fromJson(Object? json) => values.firstWhere(
    (value) => value.wire == json,
    orElse: () => throw FormatException('MeshLoginBy: $json'),
  );

  String toJson() => wire;
}

enum MeshState {
  running('running'), stopped('stopped'), starting('starting'), needsLogin('needsLogin'), needsApproval('needsApproval'), failed('failed');

  final String wire;

  const MeshState(this.wire);

  factory MeshState.fromJson(Object? json) => values.firstWhere(
    (value) => value.wire == json,
    orElse: () => throw FormatException('MeshState: $json'),
  );

  String toJson() => wire;
}

/// What reading a module's text found.
final class ModuleRead {
  final int scripts;
  final bool asksConsent;

  const ModuleRead({required this.scripts, required this.asksConsent});

  @override
  bool operator ==(Object other) =>
      other is ModuleRead && _deep.equals([other.scripts, other.asksConsent], [scripts, asksConsent]);

  @override
  int get hashCode => _deep.hash([scripts, asksConsent]);

  JsonMap toJson() => {'scripts': scripts, 'asks_consent': asksConsent};
}

/// A proxy that gave its place to an exit, as the Core lists it.
final class Moved {
  final String name;
  final String type;
  final String? dialerProxy;

  const Moved({required this.name, required this.type, this.dialerProxy});

  @override
  bool operator ==(Object other) =>
      other is Moved && _deep.equals([other.name, other.type, other.dialerProxy], [name, type, dialerProxy]);

  @override
  int get hashCode => _deep.hash([name, type, dialerProxy]);

  factory Moved.fromJson(Object? json) {
    final it = json! as JsonMap;
    return Moved(name: it['name'] as String, type: it['type'] as String, dialerProxy: it['dialerProxy'] as String?);
  }
}

enum NetworkKind {
  wifi('wifi'), cellular('cellular'), ethernet('ethernet'), other('other');

  final String wire;

  const NetworkKind(this.wire);

  factory NetworkKind.fromJson(Object? json) => values.firstWhere(
    (value) => value.wire == json,
    orElse: () => throw FormatException('NetworkKind: $json'),
  );

  String toJson() => wire;
}

final class NetworkReport {
  /// Another number is another report, which may say the same of another network.
  final int number;
  final bool wifi;
  final bool vpn;

  const NetworkReport({required this.number, required this.wifi, required this.vpn});

  @override
  bool operator ==(Object other) =>
      other is NetworkReport && _deep.equals([other.number, other.wifi, other.vpn], [number, wifi, vpn]);

  @override
  int get hashCode => _deep.hash([number, wifi, vpn]);

  factory NetworkReport.fromJson(Object? json) {
    final it = json! as JsonMap;
    return NetworkReport(number: it['number'] as int, wifi: it['wifi'] as bool, vpn: it['vpn'] as bool);
  }
}

sealed class NewResource {
  const NewResource();

  JsonMap toJson();
}

final class NewResourceSubscription extends NewResource {
  final Map<String, Object?> row;

  const NewResourceSubscription({required this.row});

  @override
  bool operator ==(Object other) =>
      other is NewResourceSubscription && _deep.equals([other.row], [row]);

  @override
  int get hashCode => _deep.hash([row]);

  @override
  JsonMap toJson() => {'kind': 'subscription', 'row': row};
}

final class NewResourceModule extends NewResource {
  final Map<String, Object?> row;
  final String? file;

  const NewResourceModule({required this.row, this.file});

  @override
  bool operator ==(Object other) =>
      other is NewResourceModule && _deep.equals([other.row, other.file], [row, file]);

  @override
  int get hashCode => _deep.hash([row, file]);

  @override
  JsonMap toJson() => {'kind': 'module', 'row': row, 'file': ?file};
}

final class NewResourceRuleSet extends NewResource {
  final Map<String, Object?> row;
  final String? file;

  const NewResourceRuleSet({required this.row, this.file});

  @override
  bool operator ==(Object other) =>
      other is NewResourceRuleSet && _deep.equals([other.row, other.file], [row, file]);

  @override
  int get hashCode => _deep.hash([row, file]);

  @override
  JsonMap toJson() => {'kind': 'rule_set', 'row': row, 'file': ?file};
}

final class NewResourceIconSet extends NewResource {
  final Map<String, Object?> row;
  final String? file;
  final String fallback;

  const NewResourceIconSet({required this.row, this.file, required this.fallback});

  @override
  bool operator ==(Object other) =>
      other is NewResourceIconSet && _deep.equals([other.row, other.file, other.fallback], [row, file, fallback]);

  @override
  int get hashCode => _deep.hash([row, file, fallback]);

  @override
  JsonMap toJson() => {'kind': 'icon_set', 'row': row, 'file': ?file, 'fallback': fallback};
}

enum NoticeKind {
  actionFailed('action_failed'), applyFailed('apply_failed'), coreFailed('core_failed'), coreLost('core_lost'), downloadFailed('download_failed'), pickFailed('pick_failed'), portRefused('port_refused'), proxyFailed('proxy_failed'), saveFailed('save_failed'), settingsFailed('settings_failed'), startFailed('start_failed'), stopFailed('stop_failed'), tunFailed('tun_failed'), updateFailed('update_failed');

  final String wire;

  const NoticeKind(this.wire);

  factory NoticeKind.fromJson(Object? json) => values.firstWhere(
    (value) => value.wire == json,
    orElse: () => throw FormatException('NoticeKind: $json'),
  );

  String toJson() => wire;
}

final class OutboundRef {
  final String name;
  final String type;

  const OutboundRef({required this.name, required this.type});

  @override
  bool operator ==(Object other) =>
      other is OutboundRef && _deep.equals([other.name, other.type], [name, type]);

  @override
  int get hashCode => _deep.hash([name, type]);

  factory OutboundRef.fromJson(Object? json) {
    final it = json! as JsonMap;
    return OutboundRef(name: it['name'] as String, type: it['type'] as String);
  }
}

/// Only the client that is the one of its `host.hello` asks the user.
final class PasswordRequest {
  final int number;
  final int client;

  const PasswordRequest({required this.number, required this.client});

  @override
  bool operator ==(Object other) =>
      other is PasswordRequest && _deep.equals([other.number, other.client], [number, client]);

  @override
  int get hashCode => _deep.hash([number, client]);

  factory PasswordRequest.fromJson(Object? json) {
    final it = json! as JsonMap;
    return PasswordRequest(number: it['number'] as int, client: it['client'] as int);
  }
}

enum ProbeState {
  asking('asking'), found('found'), failed('failed');

  final String wire;

  const ProbeState(this.wire);

  factory ProbeState.fromJson(Object? json) => values.firstWhere(
    (value) => value.wire == json,
    orElse: () => throw FormatException('ProbeState: $json'),
  );

  String toJson() => wire;
}

final class Probes {
  final Map<String, ServiceEntry> services;
  final Map<String, ExitEntry> outbounds;
  final Map<String, IpQualityCheck> qualities;

  const Probes({required this.services, required this.outbounds, required this.qualities});

  @override
  bool operator ==(Object other) =>
      other is Probes && _deep.equals([other.services, other.outbounds, other.qualities], [services, outbounds, qualities]);

  @override
  int get hashCode => _deep.hash([services, outbounds, qualities]);

  static final initial = Probes.fromJson(json.decode('{"services":{},"outbounds":{},"qualities":{}}'));

  factory Probes.fromJson(Object? json) {
    final it = json! as JsonMap;
    return Probes(services: (it['services'] as JsonMap).map((key, it) => MapEntry(key, ServiceEntry.fromJson(it))), outbounds: (it['outbounds'] as JsonMap).map((key, it) => MapEntry(key, ExitEntry.fromJson(it))), qualities: (it['qualities'] as JsonMap).map((key, it) => MapEntry(key, IpQualityCheck.fromJson(it))));
  }
}

final class ProfilePreview {
  final List<OutboundRef> proxies;
  final List<OutboundRef> proxyGroups;
  /// Those of the profile's own file, where it was read.
  final List<String>? matchRules;

  const ProfilePreview({required this.proxies, required this.proxyGroups, this.matchRules});

  @override
  bool operator ==(Object other) =>
      other is ProfilePreview && _deep.equals([other.proxies, other.proxyGroups, other.matchRules], [proxies, proxyGroups, matchRules]);

  @override
  int get hashCode => _deep.hash([proxies, proxyGroups, matchRules]);

  factory ProfilePreview.fromJson(Object? json) {
    final it = json! as JsonMap;
    return ProfilePreview(proxies: [for (final it in it['proxies'] as List) OutboundRef.fromJson(it)], proxyGroups: [for (final it in it['proxyGroups'] as List) OutboundRef.fromJson(it)], matchRules: switch (it['matchRules']) { null => null, final it => [for (final it in it as List) it as String] });
  }
}

enum ProviderKind {
  proxy('proxy'), rule('rule');

  final String wire;

  const ProviderKind(this.wire);

  factory ProviderKind.fromJson(Object? json) => values.firstWhere(
    (value) => value.wire == json,
    orElse: () => throw FormatException('ProviderKind: $json'),
  );

  String toJson() => wire;
}

final class ProxyChoice {
  final String name;
  final String type;
  /// The profile's own.
  final String? dialerProxy;
  final bool isUnfit;

  const ProxyChoice({required this.name, required this.type, this.dialerProxy, required this.isUnfit});

  @override
  bool operator ==(Object other) =>
      other is ProxyChoice && _deep.equals([other.name, other.type, other.dialerProxy, other.isUnfit], [name, type, dialerProxy, isUnfit]);

  @override
  int get hashCode => _deep.hash([name, type, dialerProxy, isUnfit]);

  factory ProxyChoice.fromJson(Object? json) {
    final it = json! as JsonMap;
    return ProxyChoice(name: it['name'] as String, type: it['type'] as String, dialerProxy: it['dialerProxy'] as String?, isUnfit: it['isUnfit'] as bool);
  }
}

sealed class Resource {
  const Resource();

  JsonMap toJson();
}

final class ResourceProfile extends Resource {
  final int id;

  const ResourceProfile({required this.id});

  @override
  bool operator ==(Object other) =>
      other is ResourceProfile && _deep.equals([other.id], [id]);

  @override
  int get hashCode => _deep.hash([id]);

  @override
  JsonMap toJson() => {'kind': 'profile', 'id': id};
}

final class ResourceScript extends Resource {
  final int id;

  const ResourceScript({required this.id});

  @override
  bool operator ==(Object other) =>
      other is ResourceScript && _deep.equals([other.id], [id]);

  @override
  int get hashCode => _deep.hash([id]);

  @override
  JsonMap toJson() => {'kind': 'script', 'id': id};
}

final class ResourceRuleSet extends Resource {
  final int id;

  const ResourceRuleSet({required this.id});

  @override
  bool operator ==(Object other) =>
      other is ResourceRuleSet && _deep.equals([other.id], [id]);

  @override
  int get hashCode => _deep.hash([id]);

  @override
  JsonMap toJson() => {'kind': 'rule_set', 'id': id};
}

final class ResourceModule extends Resource {
  final int id;

  const ResourceModule({required this.id});

  @override
  bool operator ==(Object other) =>
      other is ResourceModule && _deep.equals([other.id], [id]);

  @override
  int get hashCode => _deep.hash([id]);

  @override
  JsonMap toJson() => {'kind': 'module', 'id': id};
}

final class ResourceIconSet extends Resource {
  final int id;

  const ResourceIconSet({required this.id});

  @override
  bool operator ==(Object other) =>
      other is ResourceIconSet && _deep.equals([other.id], [id]);

  @override
  int get hashCode => _deep.hash([id]);

  @override
  JsonMap toJson() => {'kind': 'icon_set', 'id': id};
}

final class ResourceGeo extends Resource {
  final String id;

  const ResourceGeo({required this.id});

  @override
  bool operator ==(Object other) =>
      other is ResourceGeo && _deep.equals([other.id], [id]);

  @override
  int get hashCode => _deep.hash([id]);

  @override
  JsonMap toJson() => {'kind': 'geo', 'id': id};
}

sealed class RestoreSource {
  const RestoreSource();

  JsonMap toJson();
}

final class RestoreSourceArchive extends RestoreSource {
  final bool all;

  const RestoreSourceArchive({required this.all});

  @override
  bool operator ==(Object other) =>
      other is RestoreSourceArchive && _deep.equals([other.all], [all]);

  @override
  int get hashCode => _deep.hash([all]);

  @override
  JsonMap toJson() => {'archive': {'all': all}};
}

final class RestoreSourceRows extends RestoreSource {
  final Object? value;

  const RestoreSourceRows({this.value});

  @override
  bool operator ==(Object other) =>
      other is RestoreSourceRows && _deep.equals([other.value], [value]);

  @override
  int get hashCode => _deep.hash([value]);

  @override
  JsonMap toJson() => {'rows': value};
}

final class RestoredBackup {
  final Object? portReset;
  /// Why the consents were not all checked again. What was restored stays.
  final CoreMethodException? recheckError;

  const RestoredBackup({this.portReset, this.recheckError});

  @override
  bool operator ==(Object other) =>
      other is RestoredBackup && _deep.equals([other.portReset, other.recheckError], [portReset, recheckError]);

  @override
  int get hashCode => _deep.hash([portReset, recheckError]);

  factory RestoredBackup.fromJson(Object? json) {
    final it = json! as JsonMap;
    return RestoredBackup(portReset: _given(it, 'port_reset'), recheckError: switch (_given(it, 'recheck_error')) { null => null, final it => CoreMethodException.fromError(it as JsonMap) });
  }
}

/// New rows in a row's place in the list: after the one with the id `after`,
/// or first.
final class RowRun {
  final int? after;
  final List<Map<String, Object?>> rows;

  const RowRun({this.after, required this.rows});

  @override
  bool operator ==(Object other) =>
      other is RowRun && _deep.equals([other.after, other.rows], [after, rows]);

  @override
  int get hashCode => _deep.hash([after, rows]);

  JsonMap toJson() => {'after': ?after, 'rows': rows};
}

/// Why something did not start, or went.
final class RunFailure {
  final String? code;
  final String? message;
  /// The system's error where a policy of it refused the launch.
  final int? policyError;
  final ServiceFault? fault;

  const RunFailure({this.code, this.message, this.policyError, this.fault});

  @override
  bool operator ==(Object other) =>
      other is RunFailure && _deep.equals([other.code, other.message, other.policyError, other.fault], [code, message, policyError, fault]);

  @override
  int get hashCode => _deep.hash([code, message, policyError, fault]);

  factory RunFailure.fromJson(Object? json) {
    final it = json! as JsonMap;
    return RunFailure(code: _given(it, 'code') as String?, message: it['message'] as String?, policyError: it['policy_error'] as int?, fault: switch (it['fault']) { null => null, final it => ServiceFault.fromJson(it) });
  }
}

final class RunNotice {
  final int id;
  final NoticeKind kind;
  /// In the user's language, to be shown where the app is not.
  final String text;
  /// A `RunFailure`, the error of a command, a port or a list of errors.
  final Object? detail;

  const RunNotice({required this.id, required this.kind, required this.text, this.detail});

  @override
  bool operator ==(Object other) =>
      other is RunNotice && _deep.equals([other.id, other.kind, other.text, other.detail], [id, kind, text, detail]);

  @override
  int get hashCode => _deep.hash([id, kind, text, detail]);

  factory RunNotice.fromJson(Object? json) {
    final it = json! as JsonMap;
    return RunNotice(id: it['id'] as int, kind: NoticeKind.fromJson(it['kind']), text: it['text'] as String, detail: _given(it, 'detail'));
  }
}

final class RunStatus {
  final CoreStatus core;
  /// Another number is another Core, whose `core.hello` is to be asked for.
  final int session;
  final RunFailure? stoppedBy;
  final bool running;
  /// Whether the app asked the system for a start or a stop, and has not
  /// said yet what came of it.
  final bool? pendingRun;
  /// The Core listens, behind what the system is to have up for it.
  final bool ready;
  /// What the system set up is not what a start would have it set up now.
  final bool stale;
  final DateTime? startedAt;
  final bool suspended;
  final CurrentNetwork? network;
  final bool resumed;
  final bool canResume;
  final bool applying;
  final Applied applied;
  /// Another number is another apply, after which lists are to be read again.
  final int applies;
  /// Another number is another edit of what a config is made of, while no Core is there.
  final int configEdits;
  /// How many of the profile's own the config goes without.
  final int ignoredInbounds;
  /// The user's own that the config goes without, as the profile lacks what they name.
  final List<SkippedRule> skippedRules;
  final List<Warning> warnings;
  /// Those that failed and never loaded, not those still on their way.
  final List<String> unloadedRuleSets;
  final List<ServiceFault> faults;
  /// On once the Core is given one, which has it only while it listens.
  final Takeover tun;
  final Takeover proxy;
  /// The system has what this run set, whatever `proxy` says of the last change.
  final bool proxyIsOurs;
  final bool tailnetApplied;
  /// Edits of the current profile are left that the Core does not run.
  final bool unapplied;

  const RunStatus({required this.core, required this.session, this.stoppedBy, required this.running, this.pendingRun, required this.ready, required this.stale, this.startedAt, required this.suspended, this.network, required this.resumed, required this.canResume, required this.applying, required this.applied, required this.applies, required this.configEdits, required this.ignoredInbounds, required this.skippedRules, required this.warnings, required this.unloadedRuleSets, required this.faults, required this.tun, required this.proxy, required this.proxyIsOurs, required this.tailnetApplied, required this.unapplied});

  @override
  bool operator ==(Object other) =>
      other is RunStatus && _deep.equals([other.core, other.session, other.stoppedBy, other.running, other.pendingRun, other.ready, other.stale, other.startedAt, other.suspended, other.network, other.resumed, other.canResume, other.applying, other.applied, other.applies, other.configEdits, other.ignoredInbounds, other.skippedRules, other.warnings, other.unloadedRuleSets, other.faults, other.tun, other.proxy, other.proxyIsOurs, other.tailnetApplied, other.unapplied], [core, session, stoppedBy, running, pendingRun, ready, stale, startedAt, suspended, network, resumed, canResume, applying, applied, applies, configEdits, ignoredInbounds, skippedRules, warnings, unloadedRuleSets, faults, tun, proxy, proxyIsOurs, tailnetApplied, unapplied]);

  @override
  int get hashCode => _deep.hash([core, session, stoppedBy, running, pendingRun, ready, stale, startedAt, suspended, network, resumed, canResume, applying, applied, applies, configEdits, ignoredInbounds, skippedRules, warnings, unloadedRuleSets, faults, tun, proxy, proxyIsOurs, tailnetApplied, unapplied]);

  static final initial = RunStatus.fromJson(json.decode('{"core":"disconnected","session":0,"stopped_by":null,"running":false,"pending_run":null,"ready":false,"stale":false,"started_at":null,"suspended":false,"network":null,"resumed":false,"can_resume":false,"applying":false,"applied":{"state":"nothing"},"applies":0,"config_edits":0,"ignored_inbounds":0,"skipped_rules":[],"warnings":[],"unloaded_rule_sets":[],"faults":[],"tun":{"state":"off"},"proxy":{"state":"off"},"proxy_is_ours":false,"tailnet_applied":false,"unapplied":false}'));

  factory RunStatus.fromJson(Object? json) {
    final it = json! as JsonMap;
    return RunStatus(core: CoreStatus.fromJson(it['core']), session: it['session'] as int, stoppedBy: switch (_given(it, 'stopped_by')) { null => null, final it => RunFailure.fromJson(it) }, running: it['running'] as bool, pendingRun: _given(it, 'pending_run') as bool?, ready: it['ready'] as bool, stale: it['stale'] as bool, startedAt: switch (_given(it, 'started_at')) { null => null, final it => DateTime.fromMillisecondsSinceEpoch(it as int) }, suspended: it['suspended'] as bool, network: switch (_given(it, 'network')) { null => null, final it => CurrentNetwork.fromJson(it) }, resumed: it['resumed'] as bool, canResume: it['can_resume'] as bool, applying: it['applying'] as bool, applied: Applied.fromJson(it['applied']), applies: it['applies'] as int, configEdits: it['config_edits'] as int, ignoredInbounds: it['ignored_inbounds'] as int, skippedRules: [for (final it in it['skipped_rules'] as List) SkippedRule.fromJson(it)], warnings: [for (final it in it['warnings'] as List) Warning.fromJson(it)], unloadedRuleSets: [for (final it in it['unloaded_rule_sets'] as List) it as String], faults: [for (final it in it['faults'] as List) ServiceFault.fromJson(it)], tun: Takeover.fromJson(it['tun']), proxy: Takeover.fromJson(it['proxy']), proxyIsOurs: it['proxy_is_ours'] as bool, tailnetApplied: it['tailnet_applied'] as bool, unapplied: it['unapplied'] as bool);
  }
}

final class ServiceEntry {
  final ProbeState state;
  final ServiceItem? found;

  const ServiceEntry({required this.state, this.found});

  @override
  bool operator ==(Object other) =>
      other is ServiceEntry && _deep.equals([other.state, other.found], [state, found]);

  @override
  int get hashCode => _deep.hash([state, found]);

  factory ServiceEntry.fromJson(Object? json) {
    final it = json! as JsonMap;
    return ServiceEntry(state: ProbeState.fromJson(it['state']), found: switch (_given(it, 'found')) { null => null, final it => ServiceItem.fromJson(it) });
  }
}

final class ServiceFault {
  final FaultService service;
  /// The name of a `listener` fault's listener, or the top-level key that opens it;
  /// absent for a tunnel.
  final String? name;
  final String? address;
  final FaultReason reason;
  final String message;

  const ServiceFault({required this.service, this.name, this.address, required this.reason, required this.message});

  @override
  bool operator ==(Object other) =>
      other is ServiceFault && _deep.equals([other.service, other.name, other.address, other.reason, other.message], [service, name, address, reason, message]);

  @override
  int get hashCode => _deep.hash([service, name, address, reason, message]);

  factory ServiceFault.fromJson(Object? json) {
    final it = json! as JsonMap;
    return ServiceFault(service: FaultService.fromJson(it['service']), name: it['name'] as String?, address: it['address'] as String?, reason: FaultReason.fromJson(it['reason']), message: it['message'] as String);
  }
}

final class ServiceItem {
  final String name;
  final String status;
  final String? region;
  /// The address the service saw the check come from, which a node that sends
  /// the service out another way does not share with its other traffic. Only
  /// checks whose answer names it carry one.
  final String? ip;
  final int? delay;
  final List<String>? chains;
  final int checkedAt;
  final int epoch;
  final int version;

  const ServiceItem({required this.name, required this.status, this.region, this.ip, this.delay, this.chains, required this.checkedAt, required this.epoch, required this.version});

  @override
  bool operator ==(Object other) =>
      other is ServiceItem && _deep.equals([other.name, other.status, other.region, other.ip, other.delay, other.chains, other.checkedAt, other.epoch, other.version], [name, status, region, ip, delay, chains, checkedAt, epoch, version]);

  @override
  int get hashCode => _deep.hash([name, status, region, ip, delay, chains, checkedAt, epoch, version]);

  factory ServiceItem.fromJson(Object? json) {
    final it = json! as JsonMap;
    return ServiceItem(name: it['name'] as String, status: it['status'] as String, region: it['region'] as String?, ip: it['ip'] as String?, delay: it['delay'] as int?, chains: switch (it['chains']) { null => null, final it => [for (final it in it as List) it as String] }, checkedAt: it['checkedAt'] as int, epoch: it['epoch'] as int, version: it['version'] as int);
  }
}

final class SkippedRule {
  final String rule;
  final Lacking lacking;
  final String name;

  const SkippedRule({required this.rule, required this.lacking, required this.name});

  @override
  bool operator ==(Object other) =>
      other is SkippedRule && _deep.equals([other.rule, other.lacking, other.name], [rule, lacking, name]);

  @override
  int get hashCode => _deep.hash([rule, lacking, name]);

  factory SkippedRule.fromJson(Object? json) {
    final it = json! as JsonMap;
    return SkippedRule(rule: it['rule'] as String, lacking: Lacking.fromJson(it['lacking']), name: it['name'] as String);
  }
}

sealed class TailnetChangeWhat {
  const TailnetChangeWhat();

  JsonMap toJson();
}

final class TailnetChangeWhatSet extends TailnetChangeWhat {
  final Map<String, Object?> value;

  const TailnetChangeWhatSet({required this.value});

  @override
  bool operator ==(Object other) =>
      other is TailnetChangeWhatSet && _deep.equals([other.value], [value]);

  @override
  int get hashCode => _deep.hash([value]);

  @override
  JsonMap toJson() => {'set': value};
}

final class TailnetChangeWhatDialer extends TailnetChangeWhat {
  final TailnetDialer value;

  const TailnetChangeWhatDialer({required this.value});

  @override
  bool operator ==(Object other) =>
      other is TailnetChangeWhatDialer && _deep.equals([other.value], [value]);

  @override
  int get hashCode => _deep.hash([value]);

  @override
  JsonMap toJson() => {'dialer': value.toJson()};
}

final class TailnetChanged {
  final TailnetQuestion? question;

  const TailnetChanged({this.question});

  @override
  bool operator ==(Object other) =>
      other is TailnetChanged && _deep.equals([other.question], [question]);

  @override
  int get hashCode => _deep.hash([question]);

  factory TailnetChanged.fromJson(Object? json) {
    final it = json! as JsonMap;
    return TailnetChanged(question: switch (_given(it, 'question')) { null => null, final it => TailnetQuestion.fromJson(it) });
  }
}

final class TailnetDialer {
  final int profile;
  final String? seen;
  final String? name;

  const TailnetDialer({required this.profile, this.seen, this.name});

  @override
  bool operator ==(Object other) =>
      other is TailnetDialer && _deep.equals([other.profile, other.seen, other.name], [profile, seen, name]);

  @override
  int get hashCode => _deep.hash([profile, seen, name]);

  JsonMap toJson() => {'profile': profile, 'seen': ?seen, 'name': ?name};
}

final class TailnetQuestion {
  final MeshState? phase;
  final bool disabling;
  final bool newIdentity;
  /// The rest is not for the user: a change of it is another matter than the
  /// one they agreed to.
  final String ground;
  final List<Object?>? node;

  const TailnetQuestion({this.phase, required this.disabling, required this.newIdentity, required this.ground, this.node});

  @override
  bool operator ==(Object other) =>
      other is TailnetQuestion && _deep.equals([other.phase, other.disabling, other.newIdentity, other.ground, other.node], [phase, disabling, newIdentity, ground, node]);

  @override
  int get hashCode => _deep.hash([phase, disabling, newIdentity, ground, node]);

  factory TailnetQuestion.fromJson(Object? json) {
    final it = json! as JsonMap;
    return TailnetQuestion(phase: switch (_given(it, 'phase')) { null => null, final it => MeshState.fromJson(it) }, disabling: it['disabling'] as bool, newIdentity: it['new_identity'] as bool, ground: it['ground'] as String, node: switch (_given(it, 'node')) { null => null, final it => [for (final it in it as List) it] });
  }

  JsonMap toJson() => {'phase': switch (phase) { null => null, final it => it.toJson() }, 'disabling': disabling, 'new_identity': newIdentity, 'ground': ground, 'node': node};
}

sealed class Takeover {
  const Takeover();

  factory Takeover.fromJson(Object? json) => switch (json) {
    final JsonMap it when it['state'] == 'off' => const TakeoverOff(),
    final JsonMap it when it['state'] == 'pending' => const TakeoverPending(),
    final JsonMap it when it['state'] == 'on' => const TakeoverOn(),
    final JsonMap it when it['state'] == 'failed' => TakeoverFailed(why: RunFailure.fromJson(it['why'])),
    _ => throw FormatException('Takeover: $json'),
  };
}

final class TakeoverOff extends Takeover {
  const TakeoverOff();
}

final class TakeoverPending extends Takeover {
  const TakeoverPending();
}

final class TakeoverOn extends Takeover {
  const TakeoverOn();
}

final class TakeoverFailed extends Takeover {
  final RunFailure why;

  const TakeoverFailed({required this.why});

  @override
  bool operator ==(Object other) =>
      other is TakeoverFailed && _deep.equals([other.why], [why]);

  @override
  int get hashCode => _deep.hash([why]);
}

final class TransferProgress {
  final int done;
  final int? total;

  const TransferProgress({required this.done, this.total});

  @override
  bool operator ==(Object other) =>
      other is TransferProgress && _deep.equals([other.done, other.total], [done, total]);

  @override
  int get hashCode => _deep.hash([done, total]);

  factory TransferProgress.fromJson(Object? json) {
    final it = json! as JsonMap;
    return TransferProgress(done: it['done'] as int, total: _given(it, 'total') as int?);
  }
}

final class TrustCheck {
  final TrustState trust;
  /// Of Linux alone, as are the next two: browsers without the CA, by name.
  final List<String> missingStores;
  final List<String> untrustedStores;
  final String? certutilInstall;

  const TrustCheck({required this.trust, required this.missingStores, required this.untrustedStores, this.certutilInstall});

  @override
  bool operator ==(Object other) =>
      other is TrustCheck && _deep.equals([other.trust, other.missingStores, other.untrustedStores, other.certutilInstall], [trust, missingStores, untrustedStores, certutilInstall]);

  @override
  int get hashCode => _deep.hash([trust, missingStores, untrustedStores, certutilInstall]);

  factory TrustCheck.fromJson(Object? json) {
    final it = json! as JsonMap;
    return TrustCheck(trust: TrustState.fromJson(it['trust']), missingStores: [for (final it in it['missing_stores'] as List) it as String], untrustedStores: [for (final it in it['untrusted_stores'] as List) it as String], certutilInstall: _given(it, 'certutil_install') as String?);
  }
}

enum TrustInstalled {
  installed('installed');

  final String wire;

  const TrustInstalled(this.wire);

  factory TrustInstalled.fromJson(Object? json) => values.firstWhere(
    (value) => value.wire == json,
    orElse: () => throw FormatException('TrustInstalled: $json'),
  );

  String toJson() => wire;
}

final class TrustRegenerated {
  final bool removed;

  const TrustRegenerated({required this.removed});

  @override
  bool operator ==(Object other) =>
      other is TrustRegenerated && _deep.equals([other.removed], [removed]);

  @override
  int get hashCode => _deep.hash([removed]);

  factory TrustRegenerated.fromJson(Object? json) {
    final it = json! as JsonMap;
    return TrustRegenerated(removed: it['removed'] as bool);
  }
}

enum TrustRemoval {
  removed('removed'), failed('failed');

  final String wire;

  const TrustRemoval(this.wire);

  factory TrustRemoval.fromJson(Object? json) => values.firstWhere(
    (value) => value.wire == json,
    orElse: () => throw FormatException('TrustRemoval: $json'),
  );

  String toJson() => wire;
}

enum TrustState {
  notGenerated('not_generated'), notInstalled('not_installed'), ready('ready'), untrusted('untrusted');

  final String wire;

  const TrustState(this.wire);

  factory TrustState.fromJson(Object? json) => values.firstWhere(
    (value) => value.wire == json,
    orElse: () => throw FormatException('TrustState: $json'),
  );

  String toJson() => wire;
}

final class TunnelAddress {
  final String address;
  final String token;

  const TunnelAddress({required this.address, required this.token});

  @override
  bool operator ==(Object other) =>
      other is TunnelAddress && _deep.equals([other.address, other.token], [address, token]);

  @override
  int get hashCode => _deep.hash([address, token]);

  JsonMap toJson() => {'address': address, 'token': token};
}

/// One of many, under the key it has in the topic `updating`.
final class UpdateFailure {
  final String item;
  final String message;
  /// As an error of the Core has it.
  final Object? data;

  const UpdateFailure({required this.item, required this.message, this.data});

  @override
  bool operator ==(Object other) =>
      other is UpdateFailure && _deep.equals([other.item, other.message, other.data], [item, message, data]);

  @override
  int get hashCode => _deep.hash([item, message, data]);

  factory UpdateFailure.fromJson(Object? json) {
    final it = json! as JsonMap;
    return UpdateFailure(item: it['item'] as String, message: it['message'] as String, data: _given(it, 'data'));
  }
}

sealed class UpdateFound {
  const UpdateFound();

  factory UpdateFound.fromJson(Object? json) => switch (json) {
    final JsonMap it when it['found'] == 'release' => UpdateFoundRelease(tag: it['tag'] as String, notes: _given(it, 'notes') as String?),
    final JsonMap it when it['found'] == 'nothing' => const UpdateFoundNothing(),
    final JsonMap it when it['found'] == 'downloaded' => const UpdateFoundDownloaded(),
    _ => throw FormatException('UpdateFound: $json'),
  };
}

final class UpdateFoundRelease extends UpdateFound {
  final String tag;
  final String? notes;

  const UpdateFoundRelease({required this.tag, this.notes});

  @override
  bool operator ==(Object other) =>
      other is UpdateFoundRelease && _deep.equals([other.tag, other.notes], [tag, notes]);

  @override
  int get hashCode => _deep.hash([tag, notes]);
}

final class UpdateFoundNothing extends UpdateFound {
  const UpdateFoundNothing();
}

final class UpdateFoundDownloaded extends UpdateFound {
  const UpdateFoundDownloaded();
}

enum UpdateInstall {
  needsPermission('needs_permission'), notStarted('not_started'), started('started'), stopped('stopped'), settled('settled');

  final String wire;

  const UpdateInstall(this.wire);

  factory UpdateInstall.fromJson(Object? json) => values.firstWhere(
    (value) => value.wire == json,
    orElse: () => throw FormatException('UpdateInstall: $json'),
  );

  String toJson() => wire;
}

enum UsageDimension {
  app('app'), domain('domain'), host('host'), node('node');

  final String wire;

  const UsageDimension(this.wire);

  factory UsageDimension.fromJson(Object? json) => values.firstWhere(
    (value) => value.wire == json,
    orElse: () => throw FormatException('UsageDimension: $json'),
  );

  String toJson() => wire;
}

final class UsageItem {
  final UsageDimension dimension;
  final String name;

  const UsageItem({required this.dimension, required this.name});

  @override
  bool operator ==(Object other) =>
      other is UsageItem && _deep.equals([other.dimension, other.name], [dimension, name]);

  @override
  int get hashCode => _deep.hash([dimension, name]);

  JsonMap toJson() => {'dimension': dimension.toJson(), 'name': name};
}

enum UsageOrder {
  total('total'), proxy('proxy'), direct('direct'), up('up'), down('down'), name('name');

  final String wire;

  const UsageOrder(this.wire);

  factory UsageOrder.fromJson(Object? json) => values.firstWhere(
    (value) => value.wire == json,
    orElse: () => throw FormatException('UsageOrder: $json'),
  );

  String toJson() => wire;
}

final class Warning {
  final String level;
  /// A stable identifier, such as `unknown_key`, for clients that word the warning themselves.
  final String? code;
  final String path;
  final String message;
  /// The profile key the warning is about, the same wherever it was found, except a DNS
  /// upstream's, which carries its index.
  final String? key;
  /// The node or listener it is about; `message` opens with its name and `: `.
  final WarningSubject? subject;

  const Warning({required this.level, this.code, required this.path, required this.message, this.key, this.subject});

  @override
  bool operator ==(Object other) =>
      other is Warning && _deep.equals([other.level, other.code, other.path, other.message, other.key, other.subject], [level, code, path, message, key, subject]);

  @override
  int get hashCode => _deep.hash([level, code, path, message, key, subject]);

  factory Warning.fromJson(Object? json) {
    final it = json! as JsonMap;
    return Warning(level: it['level'] as String, code: it['code'] as String?, path: it['path'] as String, message: it['message'] as String, key: it['key'] as String?, subject: switch (it['subject']) { null => null, final it => WarningSubject.fromJson(it) });
  }
}

final class WarningSubject {
  /// `node` or `listener`.
  final String kind;
  final String name;

  const WarningSubject({required this.kind, required this.name});

  @override
  bool operator ==(Object other) =>
      other is WarningSubject && _deep.equals([other.kind, other.name], [kind, name]);

  @override
  int get hashCode => _deep.hash([kind, name]);

  factory WarningSubject.fromJson(Object? json) {
    final it = json! as JsonMap;
    return WarningSubject(kind: it['kind'] as String, name: it['name'] as String);
  }
}

final class WebDavStatus {
  /// None until the account was listed.
  final List<BackupFile>? files;
  final bool isListing;
  final BackupFault? fault;
  final BackupUpload? upload;
  final BackupRestore? restore;
  /// The first of `files` was uploaded since the last list.
  final bool isUploaded;

  const WebDavStatus({this.files, required this.isListing, this.fault, this.upload, this.restore, required this.isUploaded});

  @override
  bool operator ==(Object other) =>
      other is WebDavStatus && _deep.equals([other.files, other.isListing, other.fault, other.upload, other.restore, other.isUploaded], [files, isListing, fault, upload, restore, isUploaded]);

  @override
  int get hashCode => _deep.hash([files, isListing, fault, upload, restore, isUploaded]);

  static final initial = WebDavStatus.fromJson(json.decode('{"files":null,"is_listing":false,"fault":null,"upload":null,"restore":null,"is_uploaded":false}'));

  factory WebDavStatus.fromJson(Object? json) {
    final it = json! as JsonMap;
    return WebDavStatus(files: switch (_given(it, 'files')) { null => null, final it => [for (final it in it as List) BackupFile.fromJson(it)] }, isListing: it['is_listing'] as bool, fault: switch (_given(it, 'fault')) { null => null, final it => BackupFault.fromJson(it) }, upload: switch (_given(it, 'upload')) { null => null, final it => BackupUpload.fromJson(it) }, restore: switch (_given(it, 'restore')) { null => null, final it => BackupRestore.fromJson(it) }, isUploaded: it['is_uploaded'] as bool);
  }
}

/// To read the name of the Wi-Fi.
enum WifiSsidPermission {
  granted('granted'), denied('denied'), permanentlyDenied('permanentlyDenied');

  final String wire;

  const WifiSsidPermission(this.wire);

  factory WifiSsidPermission.fromJson(Object? json) => values.firstWhere(
    (value) => value.wire == json,
    orElse: () => throw FormatException('WifiSsidPermission: $json'),
  );

  String toJson() => wire;
}

/// What only the app can do.
sealed class WindowRequest {
  const WindowRequest();

  factory WindowRequest.fromJson(Object? json) => switch (json) {
    final JsonMap it when it['do'] == 'show_window' => const WindowRequestShowWindow(),
    final JsonMap it when it['do'] == 'toggle_window' => const WindowRequestToggleWindow(),
    final JsonMap it when it['do'] == 'show_proxies' => const WindowRequestShowProxies(),
    final JsonMap it when it['do'] == 'picked' => const WindowRequestPicked(),
    final JsonMap it when it['do'] == 'exit' => const WindowRequestExit(),
    _ => throw FormatException('WindowRequest: $json'),
  };
}

final class WindowRequestShowWindow extends WindowRequest {
  const WindowRequestShowWindow();
}

final class WindowRequestToggleWindow extends WindowRequest {
  const WindowRequestToggleWindow();
}

final class WindowRequestShowProxies extends WindowRequest {
  const WindowRequestShowProxies();
}

final class WindowRequestPicked extends WindowRequest {
  const WindowRequestPicked();
}

final class WindowRequestExit extends WindowRequest {
  const WindowRequestExit();
}
