import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';

import 'package:collection/collection.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';

import 'custom_import_sections.dart';
import 'custom_profile_issues.dart';
import 'custom_proxy_names.dart';

typedef ImportedProvider = ({
  String label,
  String url,
  String ageSecretKey,
  String content,
});

typedef ProviderSource = ({String url, String ageSecretKey});

typedef CustomImportApp = ({
  CoreCapabilities capabilities,
  List<String> ruleBaseTargets,
  Set<String> profileLabels,
  Set<String> providerNames,
  Map<ProviderSource, String> profileSources,
  Set<String> ruleProviderLabels,
  Map<ProviderSource, String> ruleProviderSources,
  List<Map<String, dynamic>> proxies,
  Set<String> groupNames,
});

enum CustomImportIssue {
  unreadable,
  ruleType,
  ruleOption,
  ruleSet,
  entry,
  proxy,
  provider,
}

final class CustomImportException implements Exception {
  final CustomImportIssue issue;
  final String item;
  final String detail;

  const CustomImportException(this.issue, {this.item = '', this.detail = ''});

  @override
  String toString() => 'CustomImportException(${issue.name}, $item, $detail)';
}

/// What a config brings to a custom profile, its names moved off the app's:
/// a provider whose source the app has takes that profile's nodes, a proxy
/// the app holds unchanged under the app's name, one keeping an app proxy's
/// name, server and credentials as that proxy, and any other name the app
/// already uses takes a free one, with every reference to it following.
/// A name the config repeats keeps its references on its first holder.
///
/// Groups and rules carry id 0, since snowflake ids made on another isolate
/// can repeat the UI isolate's.
/// The overrides still name things as the file does, for the host to follow.
typedef CustomProfileImport = ({
  List<ImportedProvider> proxyProviders,
  List<ImportedProvider> ruleProviders,
  List<Map<String, dynamic>> proxies,
  Set<String> profileProxies,
  List<ProxyGroup> proxyGroups,
  List<Rule> rules,
  ProfileOverrides overrides,
  Map<String, String> outboundNames,
  Map<String, String> ruleSetNames,
  List<String> skipped,
});

extension CustomProfileImportExt on CustomProfileImport {
  bool get bringsRouting =>
      proxyGroups.isNotEmpty ||
      rules.isNotEmpty ||
      profileProxies.isNotEmpty ||
      overrides.proxyProviders.isNotEmpty ||
      ruleProviders.isNotEmpty;

  bool get bringsSettings =>
      overrides.dnsOverrideKeys.isNotEmpty ||
      overrides.snifferOverrideKeys.isNotEmpty ||
      overrides.ntpOverrideKeys.isNotEmpty;
}

const _sections = {
  'dns',
  'sniffer',
  'ntp',
  'proxies',
  'proxy-providers',
  'proxy-groups',
  'rule-providers',
  'rules',
};

bool _editableProxy(Map<String, dynamic> node, CoreCapabilities core) {
  final proxy = CustomProxy(id: 0, definition: node);
  final type = proxy.type;
  if (!customProxyTypes.contains(type) ||
      !core.supportsProxyType(type) ||
      (type == 'rematch' && proxy.valueOf(.targetSubRule) != null)) {
    return false;
  }
  for (final field in [
    if (type == 'masque') ...[
      ProxyField.masqueMode,
      ProxyField.masqueNetwork,
    ] else
      ProxyField.network,
    if (type == 'mieru') ProxyField.transport,
    if (type == 'hysteria') ProxyField.protocol,
    if (type == 'ss') ProxyField.plugin,
  ]) {
    final value = proxy.valueOf(field);
    if (field == ProxyField.protocol && value == 'faketcp') continue;
    if (type == 'masque' && value == '') continue;
    if (value != null &&
        !core.supportedChoices(field, proxy.choicesOf(field)).contains(value)) {
      return false;
    }
  }
  return true;
}

CustomProfileImport readCustomProfileImport(
  ({Uint8List bytes, CustomImportApp app}) input,
) {
  final Object? document;
  try {
    document = loadPlainYaml(utf8.decode(input.bytes));
  } on FormatException {
    throw const CustomImportException(CustomImportIssue.unreadable);
  }
  if (document is! Map<String, Object?> || document.isEmpty) {
    throw const CustomImportException(.unreadable);
  }
  final app = input.app;
  final skipped = <String>[];
  final overrides = importSections(document, onSkipped: skipped.add);
  skipped.addAll(document.keys.whereNot(_sections.contains));
  final missing = <String>{};
  List<Map<String, dynamic>> nodes(List items) => _usableNodes(
    items,
    app.capabilities,
    missing: missing,
    onSkipped: skipped.add,
  );

  final declared = _mapOf(document['proxy-providers']);
  final proxyProviders = _importProviders(
    declared,
    labels: app.profileLabels,
    sources: app.profileSources,
    nodes: nodes,
    onUnusable: skipped.add,
  );
  final ruleProviders = _importProviders(
    document['rule-providers'],
    labels: app.ruleProviderLabels,
    sources: app.ruleProviderSources,
    onUnusable: skipped.add,
  );
  final groups = [
    for (final (i, group) in _listOf(document['proxy-groups']).indexed)
      if (group is Map<String, Object?>) (i + 1, group),
  ];
  final used = {
    for (final (_, group) in groups)
      if (!_takesAllProviders(group))
        for (final item in _listOf(group['use'])) '$item',
  };
  if (used.firstWhereOrNull(proxyProviders.unusable.contains)
      case final name?) {
    throw CustomImportException(.provider, item: name);
  }
  final proxies = _importProxies(
    nodes(_listOf(document['proxies'])),
    skipped: missing,
    groups: [for (final (_, group) in groups) group],
    existing: app.proxies,
    groupNames: app.groupNames,
  );
  final resolve = proxies.lookup;
  final entries = _providerEntries(
    declared ?? const {},
    proxyProviders.names,
    reserved: {
      'default',
      ...proxies.importedGroupNames,
      ...used.whereNot(proxyProviders.names.containsKey),
    },
  );

  final imported = [
    for (final (i, (position, group)) in groups.indexed)
      _importGroup(
        group,
        position,
        proxies.importedGroupNames[i],
        resolve,
        entries.names,
      ),
  ];
  final data = CustomProfileData(
    proxyGroups: imported,
    proxies: {...app.proxies.map(_nameOf), ...proxies.added.map(_nameOf)},
    ruleTargets: {...app.ruleBaseTargets, ...proxies.importedGroupNames},
    profileProxies: proxies.names,
  );
  _checkEmptyFallbacks(imported, [for (final (i, _) in groups) i], data);
  final rules = <Rule>[];
  for (final (i, item) in _listOf(document['rules']).indexed) {
    final rule = _importRule(item.toString(), resolve, ruleProviders);
    if (rule.ruleAction == RuleAction.SUB_RULE) {
      skipped.add('$item');
      continue;
    }
    final target = rule.realTarget;
    if (data.proxies.contains(target) && !isRuleLineTarget(data, target)) {
      throw CustomImportException(.ruleType, item: '#${i + 1} $item');
    }
    rules.add(rule);
  }
  return (
    proxyProviders: proxyProviders.added,
    ruleProviders: ruleProviders.added,
    proxies: proxies.added,
    profileProxies: proxies.names,
    proxyGroups: imported,
    rules: rules,
    outboundNames: _outboundNames(app, proxies.outbounds),
    ruleSetNames: ruleProviders.names,
    skipped: skipped,
    overrides: overrides.copyWith(proxyProviders: entries.options),
  );
}

Map<String, String> _outboundNames(
  CustomImportApp app,
  Map<String, String> imported,
) => {
  for (final name in [...RuleTarget.builtinTargets, ...app.ruleBaseTargets])
    name: name,
  ...imported,
  dnsByRules: dnsByRules,
};

void _checkEmptyFallbacks(
  List<ProxyGroup> groups,
  List<int> positions,
  CustomProfileData data,
) {
  for (final (i, group) in groups.indexed) {
    final target = group.emptyFallback ?? '';
    if ((data.proxies.contains(target) || data.ruleTargets.contains(target)) &&
        invalidEmptyFallback(target, data)) {
      throw CustomImportException(
        .proxy,
        item: '#${positions[i]} ${group.name} → $target',
      );
    }
  }
}

List<Object?> _listOf(Object? value) => value is List ? value : const [];

Map<String, Object?>? _mapOf(Object? value) =>
    value is Map ? Map<String, Object?>.from(value) : null;

String _nameOf(Map<String, Object?> item) => item['name']?.toString() ?? '';

/// [missing] takes the names of those left out, as written and trimmed.
List<Map<String, dynamic>> _usableNodes(
  List items,
  CoreCapabilities capabilities, {
  required Set<String> missing,
  required void Function(String name) onSkipped,
}) {
  final kept = <Map<String, dynamic>>[];
  for (final item in items) {
    if (item is Map<String, dynamic> && _editableProxy(item, capabilities)) {
      if (item.containsKey('dialer-proxy')) {
        onSkipped('${_nameOf(item)}: dialer-proxy');
      }
      kept.add(_withoutDialer(item));
    } else {
      final name = item is Map<String, dynamic> ? _nameOf(item) : '';
      if (item is Map) missing.addAll([name, name.trim()]);
      onSkipped(name.trim().isEmpty ? 'proxies' : name);
    }
  }
  return kept;
}

/// [unusable] holds the declared names nothing was taken for.
typedef _ImportedProviders = ({
  Map<String, String> names,
  List<ImportedProvider> added,
  Set<String> unusable,
});

_ImportedProviders _importProviders(
  Object? section, {
  required Set<String> labels,
  required Map<ProviderSource, String> sources,
  List<Map<String, dynamic>> Function(List)? nodes,
  required void Function(String name) onUnusable,
}) {
  final taken = {...labels};
  final bySource = {...sources};
  final byUrl = <String, String>{};
  for (final MapEntry(:key, :value) in sources.entries) {
    byUrl.putIfAbsent(key.url, () => value);
  }
  final names = <String, String>{};
  final added = <ImportedProvider>[];
  final declared = _mapOf(section) ?? const {};
  for (final MapEntry(:key, :value) in declared.entries) {
    final provider = _mapOf(value);
    if (provider == null || key.trim().isEmpty) {
      continue;
    }
    final type = provider['type'];
    final url = type == 'http' ? provider['url']?.toString().trim() ?? '' : '';
    // A `file` provider reads a path on the machine the config came from.
    if (type != 'inline' && url.isEmpty) {
      onUnusable(key);
      continue;
    }
    var content = '';
    if (type == 'inline') {
      final payload = _listOf(provider['payload']);
      final values = nodes?.call(payload) ?? payload;
      if (payload.isNotEmpty && values.isEmpty) continue;
      content = writeYaml({nodes == null ? 'payload' : 'proxies': values});
    }
    final ProviderSource source = (
      url: url,
      ageSecretKey: nodes != null && url.isNotEmpty
          ? provider['age-secret-key']?.toString().trim() ?? ''
          : '',
    );
    var label = url.isEmpty
        ? null
        : source.ageSecretKey.isEmpty
        ? byUrl[url]
        : bySource[source];
    if (label == null) {
      label = uniqueLabelFor(key, fallback: key, taken: taken.contains);
      taken.add(label);
      if (url.isNotEmpty) {
        bySource[source] = label;
        byUrl[url] ??= label;
      }
      added.add((
        label: label,
        url: url,
        ageSecretKey: source.ageSecretKey,
        content: content,
      ));
    }
    names[key] = label;
  }
  final unusable = {...declared.keys}..removeAll(names.keys);
  return (names: names, added: added, unusable: unusable);
}

/// Used by a group or not, since `include-all` takes every declared provider.
({Map<String, String> names, Map<String, ProxyProviderOptions> options})
_providerEntries(
  Map<String, Object?> declared,
  Map<String, String> labels, {
  required Set<String> reserved,
}) {
  final taken = {...reserved};
  final names = <String, String>{};
  final options = <String, ProxyProviderOptions>{};
  for (final (i, MapEntry(:key, :value)) in declared.entries.indexed) {
    final source = labels[key];
    if (source == null) continue;
    final name = uniqueLabelFor(
      key,
      fallback: key,
      taken: (name) =>
          taken.contains(name) || (name != key && declared.containsKey(name)),
    );
    taken.add(name);
    names[key] = name;
    options[name] = _decodeEntry(
      '#${i + 1} $key',
      () => _proxyProviderOptions(_mapOf(value)!),
    ).copyWith(source: source);
  }
  return (names: names, options: options);
}

Map<String, Object?> _stringified(
  Map<String, Object?> json,
  Iterable<String> keys,
) => {
  ...json,
  for (final key in keys)
    if (json[key] case final value? when value is! String)
      key: value.toString(),
};

T _decodeEntry<T>(String item, T Function() decode) {
  try {
    return decode();
  } catch (error) {
    throw CustomImportException(
      CustomImportIssue.entry,
      item: item,
      detail: compactError(error),
    );
  }
}

ProxyProviderOptions _proxyProviderOptions(Map<String, Object?> provider) {
  final healthCheck = provider['health-check'] as Map<String, Object?>?;
  final proxyOverride = provider['override'] as Map<String, Object?>?;
  return ProxyProviderOptions.fromJson({
    if (healthCheck?['enable'] == true)
      'health-check': _stringified(healthCheck!, const [
        'url',
        'expected-status',
      ]),
    'filter': provider['filter']?.toString(),
    'exclude-filter': provider['exclude-filter']?.toString(),
    if (proxyOverride != null)
      'override': _stringified(proxyOverride, const [
        'additional-prefix',
        'additional-suffix',
        'ip-version',
      ]),
  });
}

Map<String, dynamic> _withoutName(Map<String, dynamic> definition) =>
    {...definition}..remove('name');

/// Each profile picks a proxy's dialer, so the proxy keeps none of its own.
Map<String, dynamic> _withoutDialer(Map<String, dynamic> definition) =>
    {...definition}..remove('dialer-proxy');

Object? _weaklyTyped(Object? value) => switch (value) {
  final Map map => {
    for (final MapEntry(:key, :value) in map.entries)
      key.toString(): _weaklyTyped(value),
  },
  final List list => [for (final item in list) _weaklyTyped(item)],
  final num number => number.toString(),
  _ => value,
};

Object? _comparable(Map<String, dynamic> definition) =>
    _weaklyTyped(_withoutName(_withoutDialer(definition)));

List<Object?>? _identityOf(Map<String, dynamic> definition) {
  final proxy = CustomProxy(id: 0, definition: definition);
  final server = proxy.server;
  final account = [
    for (final key in proxy.accountKeys) proxy.valueOf(key)?.toString(),
  ];
  if (server == null ||
      server.isEmpty ||
      !account.any((value) => value != null && value.trim().isNotEmpty)) {
    return null;
  }
  return [proxy.name, proxy.type, server, proxy.port, ...account];
}

/// Proxies and groups share one namespace in mihomo, and in a custom profile
/// that namespace takes in the app's proxies, so a group is moved off an app
/// proxy's name as a proxy is, and a proxy off other profiles' [groupNames].
({
  String? Function(String) lookup,
  List<String> importedGroupNames,
  List<Map<String, dynamic>> added,
  Set<String> names,
  Map<String, String> outbounds,
})
_importProxies(
  List<Map<String, dynamic>> proxies, {
  Set<String> skipped = const {},
  required List<Map<String, Object?>> groups,
  required List<Map<String, dynamic>> existing,
  required Set<String> groupNames,
}) {
  const equality = DeepCollectionEquality();
  final held = LinkedHashMap<Object?, String>(
    equals: equality.equals,
    hashCode: equality.hash,
  );
  final identities = HashSet<List<Object?>>(
    equals: equality.equals,
    hashCode: equality.hash,
  );
  for (final definition in existing) {
    final name = _nameOf(definition);
    if (name.isNotEmpty) {
      held.putIfAbsent(_comparable(definition), () => name);
      if (_identityOf(definition) case final identity?) {
        identities.add(identity);
      }
    }
  }
  final existingNames = {for (final item in existing) _nameOf(item)};
  final kept = {
    for (final proxy in proxies)
      if (linkProxyName(proxy) case final name
          when !existingNames.contains(name) && !groupNames.contains(name))
        name,
    for (final group in groups)
      if (_nameOf(group).trim() case final name
          when !existingNames.contains(name))
        name,
  };
  final taken = {
    ...reservedCustomProxyNames,
    ...skipped,
    ...existingNames,
    ...groupNames,
    ...kept,
  };
  final used = <String>{};
  String freeName(String name) =>
      kept.contains(name) && used.add(name) ? name : freeProxyName(name, taken);
  final names = <String, String>{};
  final added = <Map<String, dynamic>>[];
  final brought = <String>{};
  final repeats = HashMap<List<Object?>, String>(
    equals: equality.equals,
    hashCode: equality.hash,
  );
  for (final proxy in proxies) {
    final name = linkProxyName(proxy);
    final definition = {..._withoutDialer(proxy), 'name': name};
    final comparable = _comparable(definition);
    final String imported;
    if (held[comparable] case final same?) {
      imported = same;
    } else if (identities.contains(_identityOf(definition))) {
      imported = name;
    } else if (repeats[[name, comparable]] case final first?) {
      imported = first;
    } else {
      imported =
          reservedCustomProxyNames.contains(name) || groupNames.contains(name)
          ? freeProxyName(name, taken)
          : freeName(name);
      repeats[[name, comparable]] = imported;
      added.add({...definition, 'name': imported});
    }
    names.putIfAbsent(_nameOf(proxy), () => imported);
    brought.add(imported);
  }
  final importedGroupNames = <String>[];
  for (final group in groups) {
    final imported = freeName(_nameOf(group).trim());
    names.putIfAbsent(_nameOf(group), () => imported);
    importedGroupNames.add(imported);
  }
  String? lookup(String key) =>
      names[key] ??
      (skipped.contains(key) && existingNames.contains(key)
          ? throw CustomImportException(.proxy, item: key)
          : null);

  return (
    lookup: lookup,
    importedGroupNames: importedGroupNames,
    added: added,
    names: brought,
    outbounds: names,
  );
}

/// The app proxy [definition] would be imported as: one that already holds it
/// leaves nothing [added].
({String name, Map<String, dynamic>? added}) importProxy(
  Map<String, dynamic> definition, {
  required List<Map<String, dynamic>> existing,
  required Set<String> groupNames,
}) {
  final imported = _importProxies(
    [definition],
    groups: const [],
    existing: existing,
    groupNames: groupNames,
  );
  return (
    name: imported.lookup(_nameOf(definition))!,
    added: imported.added.firstOrNull,
  );
}

/// The Core gives such a group every declared provider and ignores its `use`.
bool _takesAllProviders(Map<String, Object?> group) =>
    group['include-all'] == true || group['include-all-providers'] == true;

ProxyGroup _importGroup(
  Map<String, Object?> group,
  int position,
  String name,
  String? Function(String) resolve,
  Map<String, String> use,
) {
  bool reads(String key) =>
      groupReads(key, '${group['type']}', '${group['strategy']}');
  final json = _stringified({
    for (final MapEntry(:key, :value) in group.entries)
      if (reads(key)) key: value,
    'profileId': null,
    'memberLayout': null,
    'id': 0,
    'name': name,
    if (group.containsKey('proxies'))
      'proxies': {
        for (final item in _listOf(group['proxies']))
          resolve('$item') ?? '$item',
      }.toList(),
    if (group.containsKey('use'))
      'use': _takesAllProviders(group)
          ? null
          : {
              for (final item in _listOf(group['use'])) use['$item'] ?? '$item',
            }.toList(),
    if (group.containsKey('use-position'))
      'use-position': usePositionOf(switch (group['use-position']) {
        final Map positions when _takesAllProviders(group) => {
          for (final MapEntry(:key, :value) in positions.entries)
            if (use.containsKey('$key')) key: value,
        },
        final positions => positions,
      }, use),
    for (final key in ['empty-fallback', 'default-selected'].where(reads))
      if (group[key]?.toString() case final value? when value.isNotEmpty)
        key: resolve(value) ?? value,
  }, proxyGroupTextKeys);
  return _decodeEntry('#$position ${_nameOf(group)}', () {
    final imported = ProxyGroup.fromJson(json);
    if (!GroupType.selectableValues.contains(imported.type)) {
      throw FormatException(imported.type.value);
    }
    return imported.copyWith(usePosition: imported.effectiveUsePosition);
  });
}

Rule _importRule(
  String value,
  String? Function(String) resolve,
  _ImportedProviders sets,
) {
  final action = RuleAction.of(value);
  if (action == null) {
    throw CustomImportException(CustomImportIssue.ruleType, item: value);
  }
  if (unkeptRuleOption(value) case final option?) {
    throw CustomImportException(.ruleOption, item: value, detail: option);
  }
  if (action == RuleAction.SUB_RULE) return Rule.parse(value, id: 0);
  final rule = Rule.parse(value, id: 0, resolve: resolve);
  if (rule.ruleSets.firstWhereOrNull(sets.unusable.contains) case final name?) {
    throw CustomImportException(.ruleSet, item: name);
  }
  final renamed = rule.renamedRuleSets(sets.names);
  final read = Rule.parse(renamed.rawValue, id: 0);
  if (read.realTarget != renamed.realTarget ||
      !const IterableEquality<String>().equals(
        rule.ruleSets.map((key) => sets.names[key] ?? key),
        read.ruleSets,
      )) {
    throw CustomImportException(.ruleType, item: value);
  }
  return renamed;
}
