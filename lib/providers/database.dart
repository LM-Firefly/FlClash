import 'dart:async';

import 'package:collection/collection.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/host/app_host.dart';
import 'package:fl_clash/host/generated/host_api.dart';
import 'package:fl_clash/host/host_client.dart';
import 'package:fl_clash/host/state_queries.dart';
import 'package:fl_clash/host/state_rows.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'optimistic.dart';
import 'remembered.dart';

part 'generated/database.g.dart';

@riverpod
Stream<Set<String>> customGroupNames(Ref ref) =>
    host.watch({'proxy_groups'}, host.client.proxyGroupNames);

const RowChanges _unchanged = (set: null, unset: null);

@Riverpod(keepAlive: true)
class Profiles extends _$Profiles {
  @override
  List<Profile> build() {
    final profiles = host.cache.of(profilesTopic);
    void show() => state = profiles.value ?? const [];
    profiles.addListener(show);
    ref.onDispose(() => profiles.removeListener(show));
    return profiles.value ?? const [];
  }

  Future<void> _change(
    List<Profile> Function(List<Profile> profiles) apply,
    HostCall<Object?> call,
  ) => host.cache.change(host.cache.of(profilesTopic), apply, call);

  void _optimistic(
    List<Profile> Function(List<Profile> profiles) apply,
    HostCall<Object?> call,
  ) {
    unawaited(_change(apply, call).catchError(reportOptimisticFailure));
  }

  Future<void> pick(int id, String group, String proxy) => _change(
    (profiles) => [
      for (final profile in profiles)
        if (profile.id == id)
          profile.copyWith(
            selectedMap: proxy.isEmpty
                ? ({...profile.selectedMap}..remove(group))
                : {...profile.selectedMap, group: proxy},
          )
        else
          profile,
    ],
    HostApi.runPick(profile: id, group: group, proxy: proxy),
  );

  Future<void> put(Profile profile) =>
      save(profile).then<void>((_) {}).catchError(reportOptimisticFailure);

  /// The host may number a name another profile has, so it shows once answered.
  Future<void> rename(int id, String label) => _settle(
    HostApi.profilesUpdate(id: id, set: {'label': label}),
  ).then<void>((_) {}).catchError(reportOptimisticFailure);

  /// [file] is its config in `temp/`. A new profile, a new name and a new
  /// config show once the host has them, before this completes. False when the
  /// profile then turned out to be gone or to read from another URL.
  Future<bool> save(Profile profile, {String? file}) async {
    final previous = state.getProfile(profile.id);
    if (previous == null) {
      return _settle(
        HostApi.profilesCreate(row: profileRow(profile), file: file),
      );
    }
    final changes = rowChanges(
      profileRow(previous),
      profileRow(profile.copyWith(order: previous.order)),
    );
    if (changes == _unchanged && file == null) {
      return true;
    }
    final update = HostApi.profilesUpdate(
      id: profile.id,
      expect: file == null ? null : {'url': previous.url},
      set: changes.set,
      unset: changes.unset,
      file: file,
    );
    if (file != null ||
        previous.label != profile.label ||
        previous.url != profile.url) {
      return _settle(update);
    }
    await _change(
      (profiles) => profiles.changed(
        profile.id,
        (item) => profile.copyWith(order: item.order),
      ),
      update,
    );
    return true;
  }

  /// All or nothing. Answers with the entries left out for what they name.
  Future<List<String>> import(
    int id, {
    required Map<String, Object?> overrides,
    required Map<String, String> outboundNames,
    required Map<String, String> ruleSetNames,
    required List<ProxyGroup>? groups,
    required List<Rule>? rules,
    required List<Profile> subscriptions,
    required List<ClashProvider> ruleSets,
    required List<CustomProxy> proxies,
  }) async {
    final skipped = await host.cache.settle(
      HostApi.profilesImport(
        profile: id,
        overrides: overrides,
        outboundNames: outboundNames,
        ruleSetNames: ruleSetNames,
        groups: groups?.map(proxyGroupRow).toList(),
        rules: rules?.map(ruleRow).toList(),
        subscriptions: subscriptions.map(profileRow).toList(),
        ruleSets: ruleSets.map(ruleSetRow).toList(),
        proxies: proxies.map(customProxyRow).toList(),
      ),
    );
    return List<String>.from(skipped! as List);
  }

  Future<bool> _settle(HostCall<Object?> call) async =>
      await host.cache.settle(call) != false;

  Future<void> del(int id) => _change(
    (profiles) => profiles.without({id}),
    HostApi.profilesDelete(id: id),
  );

  void updateProfile(int profileId, Profile Function(Profile profile) builder) {
    final previous = state.getProfile(profileId);
    if (previous == null) return;
    final changes = rowChanges(
      profileRow(previous),
      profileRow(builder(previous)),
    );
    if (changes == _unchanged) return;
    _optimistic(
      (profiles) => profiles.changed(profileId, builder),
      HostApi.profilesUpdate(
        id: profileId,
        set: changes.set,
        unset: changes.unset,
      ),
    );
  }

  /// The profiles that ran the script go on without one.
  Future<void> delScript(int id) => _change(
    (profiles) => [
      for (final item in profiles)
        item.scriptId == id ? item.copyWith(scriptId: null) : item,
    ],
    HostApi.scriptsDelete(id: id),
  );

  /// Those [shown] lacks go last, and those gone by now are left out.
  void reorder(List<Profile> shown) {
    List<Profile> ordered(List<Profile> profiles, Iterable<int> ids) {
      final rest = {for (final profile in profiles) profile.id: profile};
      return [
        for (final (index, id) in ids.indexed)
          if (rest.remove(id) case final profile?)
            profile.copyWith(order: index),
        ...rest.values,
      ];
    }

    final ids = [
      for (final profile in ordered(state, shown.map((item) => item.id)))
        profile.id,
    ];
    _optimistic(
      (profiles) => ordered(profiles, ids),
      HostApi.profilesReorder(ids: ids),
    );
  }

  @override
  bool updateShouldNotify(List<Profile> previous, List<Profile> next) {
    return !profileListEquality.equals(previous, next);
  }
}

@riverpod
class Scripts extends _$Scripts
    with AsyncNotifierMixin, OptimisticMixin, OptimisticListMixin {
  @override
  Stream<List<Script>> build() {
    return settled('scripts', host.client.scripts);
  }

  void order(int oldIndex, int newIndex) =>
      arrange(oldIndex, newIndex, HostApi.scriptsReorder);
}

Future<MitmModule?> storedMitmModule(int id) async =>
    (await host.client.mitmModules()).byId(id);

const _hasModuleKey = 'has_module';

/// Whether a module is on, as last found until the modules are read.
@riverpod
bool shownHasModule(Ref ref) {
  final (isOn, hasError) = ref.watch(
    mitmModulesProvider.select(
      (state) => (state.value?.any((module) => module.enabled), state.hasError),
    ),
  );
  final last = ref.watch(lastFoundProvider(_hasModuleKey));
  return isOn ?? (!hasError && last != false);
}

@riverpod
class MitmModules extends _$MitmModules
    with AsyncNotifierMixin, OptimisticMixin, OptimisticListMixin {
  @override
  Stream<List<MitmModule>> build() {
    final remembered = ref.read(rememberedProvider.notifier);
    return settled('mitm_modules', host.client.mitmModules).map((modules) {
      remembered.keep(_hasModuleKey, modules.any((module) => module.enabled));
      return modules;
    });
  }

  /// [file] is its text in `temp/`.
  Future<MitmModule?> addFirst(
    MitmModule module, {
    required String file,
  }) async {
    final modules = await confirmed(
      HostApi.modulesCreate(
        row: mitmModuleRow(module),
        read: module.read,
        first: true,
        file: file,
      ),
    );
    return modules?.byId(module.id);
  }

  /// [previous] is what the host has.
  Future<void> change(MitmModule module, {required MitmModule previous}) {
    final (:set, :unset) = rowChanges(
      {...mitmModuleRow(previous), ...mitmModuleConsent(previous)},
      {...mitmModuleRow(module), ...mitmModuleConsent(module)},
    );
    return optimisticAsync(
      (modules) => modules.changed(
        module.id,
        (item) => module.copyWith(order: item.order),
      ),
      HostApi.modulesUpdate(id: module.id, set: set, unset: unset),
    );
  }

  /// [module] is [previous] after its text was read, which [file] holds in
  /// `temp/` when it is a new one. Null once the module is gone or reads from
  /// another URL than before.
  Future<MitmModule?> reread(
    MitmModule module, {
    required MitmModule previous,
    String? file,
  }) async {
    final (:set, :unset) = rowChanges(
      mitmModuleRow(previous),
      mitmModuleRow(module),
    );
    final modules = await confirmed(
      HostApi.modulesUpdate(
        id: module.id,
        expect: {'url': previous.url},
        set: set,
        unset: unset,
        read: module.read,
        file: file,
      ),
    );
    return modules?.byId(module.id);
  }

  /// [file] in `temp/` becomes [name], which says what it holds.
  Future<void> attach(
    MitmModule module,
    String key, {
    required String name,
    required String file,
  }) => confirmed(
    HostApi.modulesAttach(
      id: module.id,
      expect: {'url': module.url},
      key: key,
      name: name,
      file: file,
    ),
  );

  Future<void> del(int id) => optimisticAsync(
    (modules) => modules.without({id}),
    HostApi.modulesDelete(id: id),
  );

  void order(int oldIndex, int newIndex) =>
      arrange(oldIndex, newIndex, HostApi.modulesReorder);
}

@riverpod
class ClashProviders extends _$ClashProviders
    with AsyncNotifierMixin, OptimisticMixin, OptimisticListMixin {
  @override
  Stream<List<ClashProvider>> build() {
    return settled('clash_providers', host.client.ruleSets);
  }

  void put(ClashProvider provider) {
    final before = value.byId(provider.id);
    if (before == null) {
      return optimistic(
        (sets) => sets.inserted([provider], after: sets.lastOrNull?.id),
        HostApi.ruleSetsCreate(row: ruleSetRow(provider)),
      );
    }
    final (:set, :unset) = rowChanges(
      ruleSetRow(before),
      ruleSetRow(provider.copyWith(order: before.order)),
    );
    optimistic(
      (sets) => sets.changed(
        provider.id,
        (item) => provider.copyWith(order: item.order),
      ),
      HostApi.ruleSetsUpdate(id: provider.id, set: set, unset: unset),
    );
  }

  void del(int id) => delete(id, HostApi.ruleSetsDelete);

  void order(int oldIndex, int newIndex) =>
      arrange(oldIndex, newIndex, HostApi.ruleSetsReorder);
}

@Riverpod(keepAlive: true)
class IconSets extends _$IconSets
    with AsyncNotifierMixin, OptimisticMixin, OptimisticListMixin {
  @override
  Stream<List<IconSet>> build() {
    return settled('icon_sets', host.client.iconSets);
  }

  void del(int id) => delete(id, HostApi.iconSetsDelete);

  void order(int oldIndex, int newIndex) =>
      arrange(oldIndex, newIndex, HostApi.iconSetsReorder);
}

mixin RuleListMixin on OptimisticListMixin<Rule> {
  /// Whose rules these are, null for the global ones.
  int? get owner;

  void put(Rule rule) {
    final previous = value.byId(rule.id);
    if (previous == null) {
      return putAll([rule]);
    }
    final (:set, :unset) = rowChanges(ruleRow(previous), ruleRow(rule));
    optimistic(
      (rules) => rules.changed(rule.id, (_) => rule),
      HostApi.rulesUpdate(id: rule.id, set: set, unset: unset),
    );
  }

  HostCall<Object?> _insert({required List<RowRun> runs}) =>
      HostApi.rulesInsert(profile: owner, runs: runs);

  void putAll(List<Rule> rules) {
    if (rules.isNotEmpty) {
      insert(rules, ruleRow, _insert);
    }
  }

  void delAll(Iterable<int> ruleIds) => deleteAll(ruleIds, HostApi.rulesDelete);

  void insertAfterEach(Map<int, Rule> copies) =>
      insertEach(copies, ruleRow, _insert);

  void order(int oldIndex, int newIndex) =>
      move(oldIndex, newIndex, HostApi.rulesMove);
}

@riverpod
class GlobalRules extends _$GlobalRules
    with
        AsyncNotifierMixin,
        OptimisticMixin,
        OptimisticListMixin,
        RuleListMixin {
  @override
  Stream<List<Rule>> build() {
    return settled('rules', host.client.globalRules);
  }

  @override
  int? get owner => null;
}

@riverpod
Stream<int> profileGroupsCount(Ref ref, int profileId) {
  return host.watch({
    'proxy_groups',
  }, () => host.client.proxyGroupsCount(profileId));
}

/// What the standard extension adds to a profile, or a custom profile's rules.
@riverpod
class ProfileRules extends _$ProfileRules
    with
        AsyncNotifierMixin,
        OptimisticMixin,
        OptimisticListMixin,
        RuleListMixin {
  @override
  Stream<List<Rule>> build(int profileId) {
    return settled('rules', () => host.client.profileRules(profileId));
  }

  @override
  int? get owner => profileId;

  void setAll(List<Rule> rules) => optimistic(
    (_) => rules,
    HostApi.rulesReplace(profile: profileId, rows: rules.map(ruleRow).toList()),
  );
}

@riverpod
class ProxyGroups extends _$ProxyGroups
    with AsyncNotifierMixin, OptimisticMixin, OptimisticListMixin {
  @override
  Stream<List<ProxyGroup>> build(int profileId) {
    return settled('proxy_groups', () => host.client.proxyGroups(profileId));
  }

  HostCall<Object?> _insert({required List<RowRun> runs}) =>
      HostApi.groupsInsert(profile: profileId, runs: runs);

  void delAll(Iterable<int> proxyGroupIds) => deleteAll(
    proxyGroupIds,
    ({required ids}) => HostApi.groupsDelete(profile: profileId, ids: ids),
  );

  bool isNameTaken(ProxyGroup proxyGroup) => value.any(
    (item) => item.name == proxyGroup.name && item.id != proxyGroup.id,
  );

  /// A new name shows with what the host made of the references to the old one,
  /// before this completes. Anything else shows at once.
  Future<void> put(ProxyGroup proxyGroup) async {
    final previous = value.byId(proxyGroup.id);
    if (previous == null) {
      return insert(
        [proxyGroup],
        proxyGroupRow,
        _insert,
        after: value.lastOrNull?.id,
      );
    }
    final (:set, :unset) = rowChanges(
      proxyGroupRow(previous),
      proxyGroupRow(proxyGroup),
    );
    final update = HostApi.groupsUpdate(
      id: proxyGroup.id,
      set: set,
      unset: unset,
    );
    if (previous.name != proxyGroup.name) {
      await confirmed(update);
      return;
    }
    optimistic(
      (groups) => groups.changed(proxyGroup.id, (_) => proxyGroup),
      update,
    );
  }

  void insertAfterEach(Map<int, ProxyGroup> copies) =>
      insertEach(copies, proxyGroupRow, _insert);

  void order(int oldIndex, int newIndex) =>
      move(oldIndex, newIndex, HostApi.groupsMove);
}

@riverpod
class CustomProxies extends _$CustomProxies
    with AsyncNotifierMixin, OptimisticMixin, OptimisticListMixin {
  @override
  Stream<List<CustomProxy>> build() {
    return settled('custom_proxies', host.client.customProxies);
  }

  void delAll(Iterable<int> ids) => deleteAll(ids, HostApi.proxiesDelete);

  /// As [ProxyGroups.put] does with a new name.
  Future<void> put(CustomProxy proxy) async {
    final previous = value.byId(proxy.id);
    if (previous == null) {
      return insert(
        [proxy],
        customProxyRow,
        HostApi.proxiesInsert,
        after: value.lastOrNull?.id,
      );
    }
    final (:set, :unset) = rowChanges(
      customProxyRow(previous),
      customProxyRow(proxy),
    );
    final update = HostApi.proxiesUpdate(id: proxy.id, set: set, unset: unset);
    if (previous.name != proxy.name) {
      await confirmed(update);
      return;
    }
    optimistic((proxies) => proxies.changed(proxy.id, (_) => proxy), update);
  }

  void setAll(List<CustomProxy> proxies) => optimistic(
    (_) => proxies,
    HostApi.proxiesReplace(rows: proxies.map(customProxyRow).toList()),
  );

  void order(int oldIndex, int newIndex) =>
      move(oldIndex, newIndex, HostApi.proxiesMove);
}

@riverpod
class ProxyDialers extends _$ProxyDialers
    with AsyncNotifierMixin, OptimisticMixin {
  @override
  Stream<Map<int, String>> build(int profileId) {
    return settled('proxy_dialers', () => host.client.dialers(profileId));
  }

  @override
  Map<int, String> get value => state.value ?? const {};

  void set(int proxyId, String? target) => optimistic(
    (dialers) => target == null
        ? ({...dialers}..remove(proxyId))
        : {...dialers, proxyId: target},
    HostApi.dialersSet(profile: profileId, proxy: proxyId, target: target),
  );
}

@riverpod
class ProfileDisabledRuleIds extends _$ProfileDisabledRuleIds
    with AsyncNotifierMixin, OptimisticMixin {
  @override
  List<int> get value => state.value ?? [];

  @override
  Stream<List<int>> build(int profileId) {
    return settled(
      'disabled_rules',
      () => host.client.disabledRuleIds(profileId),
    );
  }

  void del(int ruleId) => _set(ruleId, disabled: false);

  void put(int ruleId) => _set(ruleId, disabled: true);

  void _set(int ruleId, {required bool disabled}) => optimistic(
    (ids) => [
      if (disabled) ruleId,
      for (final id in ids)
        if (id != ruleId) id,
    ],
    HostApi.rulesDisable(profile: profileId, rule: ruleId, disabled: disabled),
  );
}
