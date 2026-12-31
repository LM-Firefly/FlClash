part of '../state.dart';

@riverpod
Profile? currentProfile(Ref ref) {
  final profileId = ref.watch(currentProfileIdProvider);
  return ref.watch(
    profilesProvider.select((state) => state.getProfile(profileId)),
  );
}

@riverpod
Profile? profile(Ref ref, int? profileId) {
  return ref.watch(
    profilesProvider.select((state) => state.getProfile(profileId)),
  );
}

/// What [ask] answers for a profile, asked again once it differs.
Future<T> _askedOf<T>(
  Ref ref,
  int profileId,
  Future<T> Function(int profileId) ask,
) async {
  final scriptId = ref.watch(
    profileProvider(profileId).select((p) => p?.scriptId),
  );
  ref.watch(
    profileProvider(
      profileId,
    ).select((p) => (p?.type, p?.trustInbounds, p?.lastUpdateDate)),
  );
  if (scriptId != null) {
    await ref.watch(
      scriptsProvider.selectAsync(
        (scripts) => scripts.firstWhereOrNull((item) => item.id == scriptId),
      ),
    );
  }
  return ask(profileId);
}

/// Null for a custom profile, whose groups are the app's own.
@Riverpod(retry: _noRetry)
Future<ProfilePreview?> sourcePreview(Ref ref, int profileId) async {
  final type = ref.watch(profileProvider(profileId).select((p) => p?.type));
  return type == null || type == ProfileType.custom
      ? null
      : _askedOf(ref, profileId, host.client.profileOutbounds);
}

@Riverpod(retry: _noRetry)
Future<TailnetProxies> tailnetTargets(Ref ref, int id) async {
  final type = ref.watch(profileProvider(id).select((p) => p?.type));
  if (type == ProfileType.custom) {
    ref
      ..watch(proxyGroupsProvider(id))
      ..watch(customProxiesProvider);
  }
  final targets = await _askedOf(ref, id, host.client.dialTargets);
  Map<String, String> byName(List<OutboundRef> outbounds) => {
    for (final OutboundRef(:name, :type) in outbounds) name: type,
  };
  return (groups: byName(targets.proxyGroups), nodes: byName(targets.proxies));
}

@Riverpod(retry: _noRetry)
Future<String?> profileMatchTarget(Ref ref, int profileId) async {
  final preview = await ref.watch(sourcePreviewProvider(profileId).future);
  return preview == null
      ? null
      : lastMatchTarget(preview.matchRules ?? const []);
}

/// What the user set over the profile: a custom profile's own settings, with
/// the keys of the app's TUN overrides and not their values, or the app's
/// overrides for any other profile. DNS that is off in a custom profile counts
/// as not set.
@riverpod
ProfileOverrides profileOverrides(Ref ref, int? profileId) {
  final profile = ref.watch(profileProvider(profileId));
  final own = profile?.overrides ?? const ProfileOverrides();
  final inUse = own.copyWith(
    dnsOverrideKeys: own.customDnsEnabled
        ? own.dns.setKeys(own.dnsOverrideKeys)
        : {},
  );
  return profile?.type == ProfileType.custom
      ? ref.watch(
          patchClashConfigProvider.select(
            (state) => inUse.copyWith(
              tunOverrideKeys: {
                ...state.tunOverrideKeys,
                ...own.tunOverrideKeys,
              },
            ),
          ),
        )
      : ref.watch(
          patchClashConfigProvider.select(
            (state) => ProfileOverrides(
              tailscaleDialerProxy: own.tailscaleDialerProxy,
              dns: state.dns,
              dnsOverrideKeys: state.dns
                  .setKeys(state.dnsOverrideKeys)
                  .intersection(DnsOverrideKey.normalProfileKeys),
              tun: state.tunOverride,
              tunOverrideKeys: state.tunOverrideKeys,
            ),
          ),
        );
}

/// Subscription profiles double as proxy providers for custom profiles.
@riverpod
Map<String, Profile> profileProviders(Ref ref) {
  final profiles = ref.watch(profilesProvider);
  return {
    for (final profile in profiles)
      if (profile.type != ProfileType.custom) profile.realLabel: profile,
  };
}
