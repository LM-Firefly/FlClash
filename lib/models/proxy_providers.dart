import 'clash_config.dart';

typedef ListedProxyProvider = ({String name, String source, bool used});

/// Reads as the host does: `services/host/tests/proxy_providers.json`.
List<ListedProxyProvider> listedProxyProviders(
  Map<String, ProxyProviderOptions> entries,
  Iterable<ProxyGroup> groups,
) {
  final named = {for (final group in groups) ...?group.use};
  final takesAll = groups.any((group) => group.includeAllProviders == true);
  ListedProxyProvider listed(String name, String? source) => (
    name: name,
    source: source == null || source.isEmpty ? name : source,
    used: takesAll || named.contains(name),
  );
  return [
    for (final MapEntry(:key, :value) in entries.entries)
      if (value.source?.isNotEmpty == true || named.contains(key))
        listed(key, value.source),
    for (final name in named)
      if (!entries.containsKey(name)) listed(name, null),
  ];
}
