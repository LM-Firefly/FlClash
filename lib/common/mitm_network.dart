enum MitmNetworkKey {
  nameserver('nameserver'),
  defaultNameserver('default-nameserver'),
  fakeIpFilter('fake-ip-filter'),
  nameserverPolicy('nameserver-policy'),
  hosts('hosts'),
  routeAddress('route-address'),
  routeExcludeAddress('route-exclude-address'),
  bypassDomain('bypass-domain');

  const MitmNetworkKey(this.path);

  final String path;
}

class MitmListEdit {
  const MitmListEdit({
    this.replace = false,
    this.before = const [],
    this.after = const [],
  });

  final bool replace;
  final List<String> before;
  final List<String> after;

  List<String> get values => [...before, ...after];
}

List<String> _listOf(Object? value) => switch (value) {
  final List list => [for (final item in list) '$item'],
  final String text when text.isNotEmpty => [text],
  _ => const [],
};

/// The DNS, TUN and system proxy settings a module changes. A module is
/// specific where the app's overrides are general, so it goes over both them
/// and the profile.
class MitmNetwork {
  const MitmNetwork({
    this.nameserver,
    this.defaultNameserver,
    this.fakeIpFilter,
    this.nameserverPolicy = const {},
    this.hosts = const {},
    this.routeAddress = const [],
    this.routeExcludeAddress,
    this.bypassDomain,
  });

  final MitmListEdit? nameserver;
  final MitmListEdit? defaultNameserver;
  final MitmListEdit? fakeIpFilter;
  final Map<String, List<String>> nameserverPolicy;
  final Map<String, List<String>> hosts;
  final List<String> routeAddress;
  final MitmListEdit? routeExcludeAddress;
  final MitmListEdit? bypassDomain;

  /// The Core's `MitmModuleNetwork`.
  factory MitmNetwork.fromCoreJson(Map<String, Object?> json) {
    MitmListEdit? edit(Object? value) => value is Map
        ? MitmListEdit(
            replace: value['replace'] == true,
            before: _listOf(value['before']),
            after: _listOf(value['after']),
          )
        : null;
    Map<String, List<String>> entries(Object? value) => {
      for (final entry in value is List ? value : const [])
        if (entry is Map) '${entry['domain']}': _listOf(entry['values']),
    };
    return MitmNetwork(
      nameserver: edit(json['nameserver']),
      defaultNameserver: edit(json['defaultNameserver']),
      fakeIpFilter: edit(json['fakeIpFilter']),
      nameserverPolicy: entries(json['nameserverPolicy']),
      hosts: entries(json['hosts']),
      routeAddress: _listOf(json['routeAddress']),
      routeExcludeAddress: edit(json['routeExcludeAddress']),
      bypassDomain: edit(json['bypassDomain']),
    );
  }

  bool get isEmpty => changes.isEmpty;

  MitmListEdit? editOf(MitmNetworkKey key) => switch (key) {
    MitmNetworkKey.nameserver => nameserver,
    MitmNetworkKey.defaultNameserver => defaultNameserver,
    MitmNetworkKey.fakeIpFilter => fakeIpFilter,
    MitmNetworkKey.routeExcludeAddress => routeExcludeAddress,
    MitmNetworkKey.bypassDomain => bypassDomain,
    _ => null,
  };

  List<MitmNetworkChange> get changes => [
    for (final key in const [
      MitmNetworkKey.nameserver,
      MitmNetworkKey.defaultNameserver,
      MitmNetworkKey.fakeIpFilter,
    ])
      if (editOf(key) case final edit?) MitmNetworkChange(key, edit: edit),
    for (final MapEntry(:key, :value) in nameserverPolicy.entries)
      MitmNetworkChange(
        MitmNetworkKey.nameserverPolicy,
        entry: key,
        values: value,
      ),
    for (final MapEntry(:key, :value) in hosts.entries)
      MitmNetworkChange(MitmNetworkKey.hosts, entry: key, values: value),
    if (routeAddress.isNotEmpty)
      MitmNetworkChange(MitmNetworkKey.routeAddress, values: routeAddress),
    for (final key in const [
      MitmNetworkKey.routeExcludeAddress,
      MitmNetworkKey.bypassDomain,
    ])
      if (editOf(key) case final edit?) MitmNetworkChange(key, edit: edit),
  ];
}

class MitmNetworkChange {
  const MitmNetworkChange(
    this.key, {
    this.entry,
    this.values = const [],
    this.edit,
  });

  final MitmNetworkKey key;

  final String? entry;
  final List<String> values;
  final MitmListEdit? edit;

  /// Whether this sets the whole of what it changes, so whatever stood
  /// before it, the user's own setting included, no longer counts.
  bool get replaces => entry != null || (edit?.replace ?? false);

  bool replacedBy(MitmNetwork later) => switch (key) {
    MitmNetworkKey.nameserverPolicy => later.nameserverPolicy.containsKey(
      entry,
    ),
    MitmNetworkKey.hosts => later.hosts.containsKey(entry),
    _ => later.editOf(key)?.replace ?? false,
  };
}
