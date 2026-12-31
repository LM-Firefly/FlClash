part of '../state.dart';

@riverpod
Set<String> appProviderNames(Ref ref, ProviderKind kind) {
  return switch (kind) {
    ProviderKind.proxy =>
      ref
          .watch(
            profileProvidersProvider.select(
              (state) => SelectValue(state.keys.toSet()),
            ),
          )
          .value,
    ProviderKind.rule =>
      ref
          .watch(
            clashProvidersProvider.select(
              (state) => SelectValue({
                for (final provider in state.value ?? const <ClashProvider>[])
                  provider.label,
              }),
            ),
          )
          .value,
  };
}

@riverpod
List<ListedProxyProvider> customProxyProviders(Ref ref, int profileId) {
  final groups = ref.watch(proxyGroupsProvider(profileId)).value ?? const [];
  final entries = ref.watch(
    profileProvider(profileId).select(
      (profile) =>
          profile?.overrides.proxyProviders ??
          const <String, ProxyProviderOptions>{},
    ),
  );
  return listedProxyProviders(entries, groups);
}

/// Null until every source loads, so no check reads a loading one as empty.
@riverpod
CustomProfileData? customProfileData(Ref ref, int profileId) {
  final groups = ref
      .watch(
        proxyGroupsProvider(profileId).select((state) {
          return SelectValue(state.value);
        }),
      )
      .value;
  final appProxies = ref.watch(customProxiesProvider).value;
  final ownIds = {
    ...?ref.watch(
      profileProvider(
        profileId,
      ).select((profile) => profile?.overrides.profileProxies),
    ),
  };
  final profileDialers = ref.watch(proxyDialersProvider(profileId)).value;
  final ruleProvidersLoaded = ref.watch(
    clashProvidersProvider.select((state) => state.hasValue),
  );
  final configs = ref.watch(appProviderNamesProvider(ProviderKind.proxy));
  final added = ref.watch(customProxyProvidersProvider(profileId));
  final validAdded = {
    for (final provider in added)
      if (configs.contains(provider.source)) provider.name,
  };
  final ruleProviders = ref.watch(appProviderNamesProvider(ProviderKind.rule));
  final ruleExits = ref.watch(
    profileRulesProvider(profileId).select(
      (state) => SelectValue(
        state.value
            ?.where((rule) => rule.ruleAction != RuleAction.SUB_RULE)
            .map((rule) => rule.ruleTarget)
            .nonNulls
            .toSet(),
      ),
    ),
  );
  final (dnsEnabled, tailscaleDialer) = ref.watch(
    profileProvider(profileId).select(
      (profile) => (
        profile?.overrides.customDnsEnabled ?? false,
        profile?.overrides.tailscaleDialerProxy,
      ),
    ),
  );
  final names = ref.watch(customOverrideNamesProvider(profileId)).value;
  if (groups == null ||
      appProxies == null ||
      profileDialers == null ||
      ruleExits.value == null ||
      names == null ||
      !ruleProvidersLoaded) {
    return null;
  }
  return CustomProfileData(
    proxyProviders: {
      ...validAdded,
      ...configs.difference({for (final provider in added) provider.name}),
    },
    addedProxyProviders: validAdded,
    ruleProviders: ruleProviders,
    proxyGroups: groups,
    ruleTargets: {
      ...ref.watch(ruleBaseTargetsProvider),
      ...groups.map((item) => item.name),
    },
    proxies: {for (final proxy in appProxies) proxy.name},
    dialers: {
      for (final proxy in appProxies) proxy.name: ?profileDialers[proxy.id],
    },
    profileProxies: {
      for (final proxy in appProxies)
        if (ownIds.contains(proxy.id)) proxy.name,
    },
    exits: {
      ...?ruleExits.value,
      if (dnsEnabled) ...names.dns,
      ?names.ntp,
      ?tailscaleDialer,
    },
  );
}

@riverpod
bool customProfileTargetIsValid(Ref ref, int profileId, String? target) {
  return ref.watch(
    customProfileDataProvider(
      profileId,
    ).select((state) => state == null || isRuleLineTarget(state, target)),
  );
}

@riverpod
bool customProfileProxyProviderIsValid(
  Ref ref,
  int profileId,
  String? providerName,
) {
  return ref.watch(
    customProfileDataProvider(
      profileId,
    ).select((state) => state?.proxyProviders.contains(providerName) ?? true),
  );
}

@riverpod
bool customProfileRuleProviderIsValid(
  Ref ref,
  int profileId,
  String? providerName,
) {
  return ref.watch(
    customProfileDataProvider(
      profileId,
    ).select((state) => state?.ruleProviders.contains(providerName) ?? true),
  );
}

Duration? _noRetry(int retryCount, Object error) => null;

const _definitionEquality = DeepCollectionEquality();

/// Lives with the list, as a verdict can rest on a file such as an ssh key.
@riverpod
Map<Map<String, dynamic>, String> customProxyVerdicts(Ref ref) => LinkedHashMap(
  equals: _definitionEquality.equals,
  hashCode: _definitionEquality.hash,
);

@Riverpod(retry: _noRetry)
Future<Map<int, String>> customProxyCoreErrors(Ref ref) async {
  final proxies = ref
      .watch(
        customProxiesProvider.select(
          (state) => SelectValue(state.value ?? const <CustomProxy>[]),
        ),
      )
      .value;
  final verdicts = ref.watch(customProxyVerdictsProvider);
  if (proxies.isEmpty) {
    return const {};
  }
  final unchecked = [
    for (final proxy in proxies)
      if (!verdicts.containsKey(proxy.definition)) proxy.definition,
  ];
  if (unchecked.isNotEmpty) {
    final results = await ref
        .read(coreHandlerProvider)
        .validateProxies(unchecked);
    for (final (index, definition) in unchecked.indexed) {
      verdicts[definition] = results[index] ?? '';
    }
  }
  return {
    for (final proxy in proxies)
      if (verdicts[proxy.definition] case final message?
          when message.isNotEmpty)
        proxy.id: message,
  };
}

@riverpod
Map<int, List<CustomIssue>> customProxyListIssues(Ref ref) {
  final proxies =
      ref.watch(customProxiesProvider).value ?? const <CustomProxy>[];
  final coreErrors =
      ref.watch(customProxyCoreErrorsProvider).value ?? const <int, String>{};
  final groupNames =
      ref.watch(customGroupNamesProvider).value ?? const <String>{};
  final byName = <String, List<CustomProxy>>{};
  for (final proxy in proxies) {
    byName.putIfAbsent(proxy.name, () => []).add(proxy);
  }
  return {
    for (final proxy in proxies)
      if (customProxyIssues(
            proxy,
            proxies: byName[proxy.name]!,
            groupNames: groupNames,
            coreError: coreErrors[proxy.id],
          )
          case final issues when issues.isNotEmpty)
        proxy.id: issues,
  };
}

@Riverpod(retry: _noRetry)
Future<OverrideNames> customOverrideNames(Ref ref, int profileId) {
  final overrides = ref.watch(
    profileProvider(
      profileId,
    ).select((profile) => profile?.overrides ?? const ProfileOverrides()),
  );
  return host.client.overrideNames(overrides);
}

typedef ReferencedProviders = ({
  List<ListedProxyProvider> proxy,
  List<String> rule,
});

/// The app's own proxies the profile names, null until they load.
@riverpod
List<CustomProxy>? customNamedProxies(Ref ref, int profileId) {
  final data = ref.watch(customProfileDataProvider(profileId));
  final proxies = ref.watch(customProxiesProvider).value;
  return data == null || proxies == null
      ? null
      : [
          for (final proxy in proxies)
            if (data.namedProxies.contains(proxy.name)) proxy,
        ];
}

/// The added proxy providers, and the rule providers the rules name.
@riverpod
ReferencedProviders customReferencedProviders(Ref ref, int profileId) {
  final rules = ref.watch(profileRulesProvider(profileId)).value ?? const [];
  final overrideNames = ref.watch(customOverrideNamesProvider(profileId)).value;
  return (
    proxy: ref.watch(customProxyProvidersProvider(profileId)),
    rule: {
      for (final rule in rules) ...rule.ruleSets,
      ...?overrideNames?.ruleSets,
    }.toList(),
  );
}

/// Keeps the last result while a large profile is checked in an isolate.
@Riverpod(name: 'customProfileIssuesProvider')
class CustomProfileIssuesState extends _$CustomProfileIssuesState {
  late final _check = LatestCompute<CustomIssueInput, CustomProfileIssues>(
    collectCustomIssues,
    (issues) => state = issues,
  );

  @override
  CustomProfileIssues build(int profileId) {
    ref.onDispose(_check.cancel);
    final data = ref.watch(customProfileDataProvider(profileId));
    final proxies = ref.watch(customNamedProxiesProvider(profileId));
    final rules =
        ref.watch(profileRulesProvider(profileId)).value ?? const <Rule>[];
    final (:dnsEnabled, :ntpEnabled) = ref.watch(
      profileProvider(profileId).select((profile) {
        final overrides = profile?.overrides ?? const ProfileOverrides();
        return (
          dnsEnabled: overrides.customDnsEnabled,
          ntpEnabled: overrides.customNtpEnabled,
        );
      }),
    );
    final names = ref.watch(customOverrideNamesProvider(profileId)).value;
    if (data == null) {
      return const CustomProfileIssues();
    }
    final CustomIssueInput input = (
      data: data,
      rules: rules,
      dialed: [
        for (final proxy in proxies ?? const <CustomProxy>[])
          if (data.dialers.containsKey(proxy.name)) proxy,
      ],
      dnsProxies: [if (dnsEnabled) ...?names?.dns],
      ntpProxy: ntpEnabled ? names?.ntp : null,
    );
    if (rules.length + customGroupWorkOf(data) < customInlineCheckWork) {
      return collectCustomIssues(input);
    }
    _check.run(input);
    return stateOrNull ?? const CustomProfileIssues();
  }
}

@Riverpod(name: 'proxyGroupProvider')
class ProxyGroupProvider extends _$ProxyGroupProvider
    with AutoDisposeNotifierMixin {
  @override
  ProxyGroup build() {
    throw StateError('proxyGroupProvider must be overridden before it is read');
  }
}

@Riverpod(name: 'customProxyProvider')
class CustomProxyProvider extends _$CustomProxyProvider
    with AutoDisposeNotifierMixin {
  @override
  CustomProxy build() {
    throw StateError(
      'customProxyProvider must be overridden before it is read',
    );
  }
}

@Riverpod(name: 'proxyProviderOptionsProvider')
class ProxyProviderOptionsProvider extends _$ProxyProviderOptionsProvider
    with AutoDisposeNotifierMixin {
  @override
  ProxyProviderOptions build() {
    throw StateError(
      'proxyProviderOptionsProvider must be overridden before it is read',
    );
  }
}

@Riverpod(name: 'proxyProviderNameProvider')
class ProxyProviderNameProvider extends _$ProxyProviderNameProvider
    with AutoDisposeNotifierMixin {
  @override
  String build() {
    throw StateError(
      'proxyProviderNameProvider must be overridden before it is read',
    );
  }
}

@Riverpod(name: 'ruleProvider')
class RuleProvider extends _$RuleProvider with AutoDisposeNotifierMixin {
  @override
  Rule build() {
    throw StateError('ruleProvider must be overridden before it is read');
  }
}
