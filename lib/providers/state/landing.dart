part of '../state.dart';

@Riverpod(retry: _noRetry)
Future<List<Landing>> landings(Ref ref, int profileId) async {
  final links = ref.watch(
    profileProvider(profileId).select(
      (profile) => SelectValue(
        profile == null ? const <LandingLink>[] : linksOf(profile.overrides),
      ),
    ),
  );
  if (links.value.isEmpty) {
    return const [];
  }
  ref.watch(customProxiesProvider);
  return _askedOf(ref, profileId, host.client.landings);
}

@Riverpod(retry: _noRetry)
Future<LandingChoices> landingChoices(Ref ref, int profileId) {
  ref.watch(customProxiesProvider);
  return _askedOf(ref, profileId, host.client.landingChoices);
}

@riverpod
Map<String, Proxy> listedProxies(Ref ref) => {
  for (final group in ref.watch(groupsProvider))
    for (final proxy in group.all) proxy.name: proxy,
};

/// A proxy a path runs through. [tests] is what a delay test of the path up
/// to it asks for, null where the Core has not named it.
typedef PathHop = ({
  String name,
  String? tests,
  String type,
  bool isExit,
  LandingFault? fault,
});

/// [status] is null where nothing goes through another, [cutAt] is what has
/// the link that is cut, and [canTest] is off where the Core may run another
/// path than this.
/// [picks] has the proxy that each group before a hop stands for.
typedef ProxyPath = ({
  List<PathHop> hops,
  List<Map<String, String>> picks,
  PathStatus? status,
  String? cutAt,
  bool canTest,
  List<String> withoutUdp,
});

/// Null for what has no link of its own, even where its path runs through one.
@riverpod
PathStatus? ownPathStatus(Ref ref, String name, {required bool isGroup}) {
  final isLinked = ref.watch(
    currentProfileProvider.select((profile) {
      final overrides = profile?.overrides;
      return overrides != null &&
          (isGroup
              ? overrides.landingProxies.containsKey(name)
              : overrides.proxyExits.containsKey(name) ||
                    overrides.dialerProxies.containsKey(name));
    }),
  );
  final isOwn =
      isLinked ||
      !isGroup &&
          ref.watch(
            listedProxiesProvider.select(
              (listed) => listed[name]?.dialerProxy != null,
            ),
          );
  return isOwn
      ? ref.watch(
          proxyPathProvider(
            name,
            isGroup: isGroup,
          ).select((path) => path.status),
        )
      : null;
}

@riverpod
bool hasGroupPath(Ref ref) => ref
    .watch(currentGroupsStateProvider)
    .value
    .any(
      (group) =>
          ref.watch(ownPathStatusProvider(group.name, isGroup: true)) != null,
    );

/// Follows a path back from its end.
class _PathWalk {
  _PathWalk(this._ref, this._landings)
    : _links = _ref.watch(
        currentProfileProvider.select(
          (profile) =>
              SelectValue(profile == null ? null : linksOf(profile.overrides)),
        ),
      ),
      _own = _ref.watch(customProxiesProvider).value,
      _listed = _ref.watch(listedProxiesProvider);

  final Ref _ref;
  final AsyncValue<List<Landing>> _landings;
  final SelectValue<List<LandingLink>?> _links;
  final List<CustomProxy>? _own;
  final Map<String, Proxy> _listed;
  final hops = <PathHop>[];
  final withoutUdp = <String>{};
  final _seen = <String>{};
  final _groupOf = <String, String>{};
  String? cutAt;

  Map<String, String> picksBefore(int index) => {
    for (final PathHop(:tests) in hops.take(index)) ?_groupOf[tests]: ?tests,
  };

  bool get isUnread => _landings.hasError;

  /// Without what was made of it where the host could not read the profile.
  (LandingLink, Landing?)? linkOf(LinkKind kind, String key) {
    final link = _links.value?.firstWhereOrNull(
      (link) => link.kind == kind && link.key == key,
    );
    final made = isUnread ? null : link?.madeOf(_landings.value);
    withoutUdp.addAll(made?.withoutUdp ?? const []);
    if (made?.isCut ?? false) {
      cutAt ??= key;
    }
    return link == null || made == null && !isUnread ? null : (link, made);
  }

  String typeOf(LinkedProxy to) =>
      (to.proxy == null
          ? _listed[to.name]?.type
          : _own?.firstWhereOrNull((it) => it.id == to.proxy)?.type) ??
      '';

  late final _moved = {
    for (final made in isUnread ? const <Landing>[] : _landings.value ?? [])
      made.front: ?made.moved,
  };

  /// [isFront] is for what another dials through, by either name of a proxy
  /// that gave its place to an exit.
  void add(
    String name, {
    bool isExit = false,
    bool isFront = false,
    bool isNamed = true,
    LandingFault? fault,
  }) {
    final held = !isFront
        ? null
        : _moved.entries.firstWhereOrNull(
            (it) => it.key == name || it.value.name == name,
          );
    final real =
        held?.key ??
        _ref.watch(
          realSelectedProxyStateProvider(
            name,
          ).select((state) => state.proxyName),
        );
    final tests = held?.value.name ?? (isNamed ? real : null);
    if (!_seen.add(held?.value.name ?? real)) {
      return;
    }
    if (tests == real && real != name) {
      _groupOf[real] = name;
    }
    final place = held == null ? linkOf(LinkKind.front, real) : null;
    if (place case (final link, final made)) {
      hops.insert(0, (
        name: link.exit,
        tests: tests,
        type: typeOf(link.to),
        isExit: isExit,
        fault: fault ?? made?.exitFault,
      ));
      if (made?.moved != null) {
        add(real, isFront: true, fault: made?.frontFault);
      } else {
        hops.insert(0, (
          name: real,
          tests: null,
          type: '',
          isExit: false,
          fault: made?.frontFault,
        ));
      }
      return;
    }
    final group = held == null && !isExit
        ? _ref.watch(groupsProvider).getGroup(name)
        : null;
    final proxy = _listed[real];
    final dialer = held == null ? proxy?.dialerProxy : held.value.dialerProxy;
    final (link, made) = linkOf(LinkKind.exit, real) ?? (null, null);
    hops.insert(0, (
      name: real,
      tests: tests,
      type: held?.value.type ?? group?.type.name ?? proxy?.type ?? '',
      isExit: isExit,
      fault: fault ?? made?.exitFault,
    ));
    if (link != null &&
        (made == null || made.frontFault != null || link.to.proxy != null)) {
      hops.insert(0, (
        name: link.front,
        tests: made == null || made.isCut ? null : dialer,
        type: typeOf(link.to),
        isExit: false,
        fault: made?.frontFault,
      ));
    } else if (dialer ?? made?.front case final front?) {
      add(front, isFront: true, isNamed: dialer != null);
    }
  }
}

/// The path that starts at a group or ends at a proxy, nearest hop first.
@riverpod
ProxyPath proxyPath(Ref ref, String name, {required bool isGroup}) {
  final profileId = ref.watch(currentProfileIdProvider);
  final walk = _PathWalk(
    ref,
    profileId == null
        ? const AsyncData(<Landing>[])
        : ref.watch(landingsProvider(profileId)),
  );
  final isUnapplied = ref.watch(
    runStateProvider.select((run) => run.unapplied),
  );
  if (isGroup ? walk.linkOf(LinkKind.group, name) : null case (
    final link,
    final made,
  )) {
    walk.hops.add((
      name: link.exit,
      tests: made?.path,
      type: walk.typeOf(link.to),
      isExit: true,
      fault: made?.exitFault,
    ));
    walk.add(name, fault: made?.frontFault);
  } else {
    walk.add(name, isExit: true);
  }
  final _PathWalk(:hops, :cutAt, :isUnread, :withoutUdp) = walk;
  final isPlain = hops.length < 2;
  final picks = [
    for (final index in Iterable<int>.generate(hops.length))
      walk.picksBefore(index),
  ];
  while (hops.length > 4) {
    final left = hops.first.fault == null ? 0 : 1;
    hops.removeAt(left);
    picks.removeAt(left);
  }
  return (
    hops: hops,
    picks: picks,
    status: isPlain
        ? null
        : cutAt != null
        ? PathStatus.cut
        : isUnread
        ? PathStatus.unread
        : PathStatus.whole,
    cutAt: cutAt,
    canTest:
        !isUnread &&
        !isUnapplied &&
        cutAt == null &&
        hops.every((hop) => hop.tests != null),
    withoutUdp: withoutUdp.toList(),
  );
}
