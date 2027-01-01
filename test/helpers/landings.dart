import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/host/generated/host_api.dart' show Moved;
import 'package:fl_clash/host/run.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod/misc.dart' show Override;

import 'shown_run.dart';
import 'test_profiles.dart';

const homeProxy = CustomProxy(
  id: 1,
  definition: {'name': 'Home', 'type': 'socks5'},
);

Landing landing(
  String front,
  String exit, {
  LinkKind kind = LinkKind.group,
  LandingFault? frontFault,
  LandingFault? exitFault,
  Moved? moved,
  List<String> withoutUdp = const [],
}) => Landing(
  front: front,
  exit: exit,
  kind: kind,
  path: switch (kind) {
    LinkKind.group => '$front → $exit',
    LinkKind.front => front,
    LinkKind.exit => exit,
  },
  frontFault: frontFault,
  exitFault: exitFault,
  moved: moved,
  withoutUdp: withoutUdp,
);

Group landingGroup(String name, List<Proxy> all, {String? now}) => Group(
  type: GroupType.Selector,
  name: name,
  hidden: false,
  now: now ?? all.first.name,
  all: all,
);

LandingChoices listedChoices(
  List<String> groups,
  List<String> proxies, {
  Map<String, String> dialers = const {},
  Set<String> unfit = const {},
}) => LandingChoices(
  proxies: [
    for (final name in proxies)
      ProxyChoice(
        name: name,
        type: 'ss',
        dialerProxy: dialers[name],
        isUnfit: unfit.contains(name),
      ),
  ],
  proxyGroups: [
    for (final name in groups)
      GroupChoice(
        name: name,
        type: 'select',
        proxies: proxies,
        takesEveryProxy: false,
      ),
  ],
  unfit: const [],
);

class CountedProfiles extends TestProfiles {
  CountedProfiles(super.initial);

  int writes = 0;

  @override
  void updateProfile(int profileId, Profile Function(Profile profile) builder) {
    writes++;
    super.updateProfile(profileId, builder);
  }
}

/// A current profile with [overrides], of which the host makes [landings].
ProviderContainer landingContainer({
  ProfileOverrides overrides = const ProfileOverrides(),
  List<Group> groups = const [],
  List<CustomProxy> own = const [homeProxy],
  List<Landing> Function()? landings,
  Future<LandingChoices> Function()? choices,
  Size size = const Size(500, 1400),
  ProfileType type = ProfileType.url,
  List<Override> others = const [],
}) {
  final profile = Profile.normal().copyWith(
    type: type,
    overrides: overrides,
    currentGroupName: groups.firstOrNull?.name,
  );
  final container = ProviderContainer(
    overrides: [
      initProvider.overrideWithBuild((_, _) => true),
      runStateProvider.overrideWith(ShownRun.new),
      currentProfileIdProvider.overrideWithBuild((_, _) => profile.id),
      profilesProvider.overrideWith(() => CountedProfiles([profile])),
      customProxiesProvider.overrideWithBuild((_, _) => Stream.value(own)),
      landingsProvider(
        profile.id,
      ).overrideWith((_) async => landings?.call() ?? const []),
      landingChoicesProvider(profile.id).overrideWith(
        (_) => choices?.call() ?? Future.value(listedChoices([], [])),
      ),
      ...others,
    ],
  );
  globalState.container = container;
  container.read(viewSizeProvider.notifier).value = size;
  container.read(groupsProvider.notifier).value = groups;
  container.listen(currentProfileProvider, (_, _) {});
  return container;
}
