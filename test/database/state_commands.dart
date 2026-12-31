import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:fl_clash/common/app_localizations.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/host/ip_quality.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/database.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' hide equals;
import 'package:sqlite3/sqlite3.dart' show Database;

import '../drift/database.dart' as fl;
import '../helpers/app_paths.dart';
import '../helpers/host.dart';

/// With `UPDATE_STATE_SAMPLES=1` it writes what the tests of `services/host`
/// read.
void expectStateSample(String name, Object found) {
  final file = File(join('services', 'host', 'tests', '$name.json'));
  if (Platform.environment['UPDATE_STATE_SAMPLES'] == '1') {
    const encoder = JsonEncoder.withIndent(' ');
    file.parent.createSync(recursive: true);
    // Test files run beside each other, and more than one writes the seed.
    File('${file.path}.$pid')
      ..writeAsStringSync('${encoder.convert(found)}\n')
      ..renameSync(file.path);
  }
  expect(json.decode(json.encode(found)), json.decode(file.readAsStringSync()));
}

/// Makes each change through the notifiers and holds the commands it sends to
/// the ones `services/host` is tested with.
void testStateCommands(
  Map<String, FutureOr<Object?> Function(ProviderContainer container)> changes,
) {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() => loadAppLocalizations(const Locale('en')));

  for (final MapEntry(key: name, value: change) in changes.entries) {
    test(name, () async {
      final store = await useSeededHost();
      File(join(store.home.path, 'temp', 'given'))
        ..createSync(recursive: true)
        ..writeAsStringSync('given');
      final container = ProviderContainer();
      addTearDown(container.dispose);
      for (final provider in <ProviderListenable<Object?>>[
        profilesProvider,
        globalRulesProvider,
        profileRulesProvider(2),
        proxyGroupsProvider(2),
        profileDisabledRuleIdsProvider(2),
        customProxiesProvider,
        proxyDialersProvider(2),
        scriptsProvider,
        clashProvidersProvider,
        mitmModulesProvider,
        iconSetsProvider,
      ]) {
        container.listen(provider, (_, _) {});
      }
      await pumpEventQueue();

      store.calls.clear();
      await change(container);
      await pumpEventQueue(times: 200);
      final sample = _sampleOf('commands/$name') as Map;
      expect([
        for (final (method, params) in store.calls)
          if (!_queries.contains(method) && method != 'remembered.put')
            {'method': method, 'params': _asSampled(params)},
      ], sample['calls']);
    });
  }
}

Object? _sampleOf(String name) => json.decode(
  File(join('services', 'host', 'tests', '$name.json')).readAsStringSync(),
);

final _queries = {
  for (final query in _sampleOf('queries')! as List) (query as Map)['method'],
};

Object? _asSampled(Object? params) => json.decode(
  json.encode({...params! as Map}..remove('file')),
  reviver: (key, value) =>
      _timeColumns.contains(key) && value is int && value > _now ? 0 : value,
);

Future<TestState> useSeededHost() async {
  final home = await Directory.systemTemp.createTemp('state_commands');
  addTearDown(() => home.delete(recursive: true));
  await useAppPaths(home);
  final database = fl.Database.onFile(File(join(home.path, 'database.sqlite')));
  await _seed(database);
  await database.close();
  return useTestHost();
}

Future<fl.Database> seededDatabase(Database raw) async {
  final database = fl.Database(
    NativeDatabase.opened(raw, closeUnderlyingOnClose: false),
  );
  await _seed(database);
  return database;
}

final airport = Profile(
  id: 1,
  type: ProfileType.url,
  label: 'Airport',
  url: 'https://sub.example.org/airport',
  autoUpdateDuration: const Duration(hours: 1),
  selectedMap: const {'Proxy': 'HK', 'Auto': 'JP'},
  lastUpdateDate: DateTime.fromMillisecondsSinceEpoch(1750000000000),
  order: 0,
);

const mine = Profile(
  id: 2,
  type: ProfileType.custom,
  label: 'Mine',
  autoUpdate: false,
  autoUpdateDuration: Duration(days: 1),
  currentGroupName: 'Auto',
  selectedMap: {'Proxy': 'Auto', 'Auto': 'HK', 'Media': 'Auto'},
  unfoldSet: {'Auto', 'Proxy'},
  exitTargets: {'#1': 'Auto'},
  order: 1,
  overrides: ProfileOverrides(
    dns: Dns(
      nameserver: ['https://dns.example/q#Auto', 'tls://1.1.1.1#h3=true&Auto'],
      fallback: ['ts://Auto/x', '8.8.8.8#Other'],
      nameserverPolicy: ServerPolicy({
        '+.example.org': '1.1.1.1#Auto; 8.8.8.8',
        'rule-set:ads': '9.9.9.9',
      }),
    ),
    dnsOverrideKeys: {DnsOverrideKey.nameserver},
    ntp: Ntp(dialerProxy: 'Auto'),
    proxyProviders: {
      'Airport': ProxyProviderOptions(filter: 'HK'),
      'Local': ProxyProviderOptions(filter: 'JP'),
    },
    tailscaleDialerProxy: 'Auto',
  ),
);

const other = Profile(
  id: 3,
  type: ProfileType.custom,
  label: 'Other',
  autoUpdateDuration: Duration.zero,
  selectedMap: {'Auto': 'HK'},
  order: 2,
  overrides: ProfileOverrides(
    dns: Dns(
      nameserverPolicy: ServerPolicy({
        'rule-set:ads': '1.1.1.1#HK',
        'Rule-Set:lan,ads:x,ads': '8.8.8.8',
        'rule-set:ads:x': '9.9.9.9',
      }),
      proxyServerNameserverPolicy: ServerPolicy({
        'rule-set:ads,lan': '8.8.4.4',
      }),
      fakeIpFilter: [
        'rule-set:ads:ads',
        ' rule-set , ads , fake-ip',
        'NOT,((RULE-SET,ads)),real-ip',
        '+.ads',
      ],
    ),
    sniffer: Sniffer(
      forceDomain: ['rule-set:ads', 'ads'],
      skipDomain: ['rule-set:lan'],
      skipSrcAddress: ['RULE-SET:ads,lan'],
      skipDstAddress: ['rule-set:ads'],
    ),
  ),
);

const local = Profile(
  id: 4,
  label: 'Local',
  autoUpdateDuration: Duration.zero,
  scriptId: 7,
);

const auto = ProxyGroup(
  id: 21,
  name: 'Auto',
  type: GroupType.URLTest,
  proxies: ['HK', 'JP'],
  use: ['Airport', 'Local'],
  usePosition: {'Airport': 1},
  interval: 300,
);

const proxy = ProxyGroup(
  id: 22,
  name: 'Proxy',
  type: GroupType.Selector,
  proxies: ['Auto', 'DIRECT'],
  defaultSelected: 'Auto',
  emptyFallback: 'Auto',
);

const media = ProxyGroup(
  id: 23,
  name: 'Media',
  type: GroupType.Selector,
  use: ['Local'],
);

Rule ruleOf(int id, String text) => Rule.parse(text, id: id);

final rules = [
  ruleOf(31, 'DOMAIN-SUFFIX,example.org,Auto'),
  ruleOf(32, 'IP-CIDR,10.0.0.0/8,DIRECT,no-resolve'),
  ruleOf(33, 'MATCH,Auto'),
];

final globalRules = [
  ruleOf(41, 'DOMAIN,a.example,Auto'),
  ruleOf(42, 'DOMAIN,b.example,DIRECT'),
];

final otherRules = [
  ruleOf(44, 'AND,((RULE-SET,ads),(rule-set, ads ,src),(NETWORK,udp)),HK'),
  ruleOf(45, 'RULE-SET,ads,DIRECT'),
  ruleOf(47, 'OR,((RULE-SET,lan),(DOMAIN,ads)),HK'),
];

final time = DateTime.fromMillisecondsSinceEpoch(1750000000000);

const hk = CustomProxy(id: 51, definition: {'name': 'HK', 'type': 'direct'});

const jp = CustomProxy(
  id: 52,
  definition: {'name': 'JP', 'type': 'direct', 'udp': true},
);

final remoteScript = Script(
  id: 7,
  label: 'Remote',
  lastUpdateTime: time,
  url: 'https://scripts.example/a.js',
);

final localScript = Script(id: 8, label: 'Local', lastUpdateTime: time);

const ads = ClashProvider(
  id: 61,
  label: 'ads',
  url: 'https://rules.example/ads.mrs',
  behavior: RuleProviderBehavior.domain,
  format: RuleProviderFormat.mrs,
  order: 0,
);

const lan = ClashProvider(id: 62, label: 'lan');

final remoteModule = MitmModule(
  id: 71,
  name: 'Remote',
  url: 'https://modules.example/a.module',
  enabled: false,
  arguments: const {'key': 'value'},
  scripts: 1,
  lastUpdateTime: time,
  order: 0,
);

final localModule = MitmModule(
  id: 72,
  name: 'Local',
  resources: const {
    'a/b.bin': 'given.bin',
    'https://modules.example/b.js': 'fetched.js',
  },
  lastUpdateTime: time,
);

final icons = [
  IconSet(
    id: 81,
    name: 'Flags',
    url: 'https://icons.example/set.json',
    icons: const [IconSetIcon(name: 'hk', url: 'https://icons.example/hk')],
    lastUpdateTime: time,
  ),
  const IconSet(id: 82, name: 'Empty'),
];

const usedIcon = 'https://icons.example/used.png';

const quality = IpQuality(
  ip: '192.0.2.1',
  type: IpType.hosting,
  reports: [],
  asn: 64500,
);

Future<void> _seed(fl.Database database) => database.transaction(() async {
  for (final profile in [airport, mine, other, local]) {
    await database.profiles.put(profile.toCompanion());
  }
  for (final (index, group) in [auto, proxy, media].indexed) {
    await database.proxyGroups.put(group.toCompanion(2, 'a$index'));
  }
  await database.proxyGroups.put(auto.copyWith(id: 24).toCompanion(3, 'a0'));
  for (final (index, rule) in rules.indexed) {
    await database.rulesDao.putRule(rule, profileId: 2, order: 'a$index');
  }
  for (final (index, rule) in globalRules.indexed) {
    await database.rulesDao.putRule(rule, order: 'a$index');
  }
  await database.rulesDao.putDisabled(2, 41);
  for (final (index, rule) in otherRules.indexed) {
    await database.rulesDao.putRule(rule, profileId: 3, order: 'a$index');
  }
  await database.rulesDao.putRule(
    ruleOf(46, 'RULE-SET,ads,REJECT'),
    profileId: 4,
    order: 'a0',
  );
  for (final (index, proxy) in [hk, jp].indexed) {
    await database.customProxies.put(proxy.toCompanion('a$index'));
  }
  for (final script in [remoteScript, localScript]) {
    await database.scripts.put(script.toCompanion());
  }
  for (final provider in [ads, lan]) {
    await database.clashProviders.put(provider.toCompanion());
  }
  for (final module in [remoteModule, localModule]) {
    await database.mitmModules.put(module.toCompanion());
  }
  for (final set in icons) {
    await database.iconSets.put(set.toCompanion());
  }
  await database.iconRecordsDao.put(usedIcon);
  await database.ipQualitiesDao.put(
    IpQuality(
      ip: '192.0.2.9',
      type: quality.type,
      reports: quality.reports,
      asn: quality.asn,
    ),
    time,
    Duration.zero,
  );
  await database.proxyDialersDao.set(2, 51, 'Auto');
  await database.proxyDialersDao.set(3, 51, 'Auto');
});

const _nestedColumns = {
  'selected_map',
  'unfold_set',
  'subscription_info',
  'overrides',
  'exit_targets',
  'definition',
  'proxies',
  'use',
  'empty_options',
  'icons',
  'arguments',
  'resources',
  'quality',
};

const _timeColumns = {'last_accessed', 'last_update_time', 'checked_at'};
const _now = 1790000000;

Object? _nested(String column, Object? value) =>
    value is String && _nestedColumns.contains(column)
    ? json.decode(value)
    : value;

Map<String, Object?> rowsIn(Database raw) => {
  for (final table in raw.select(
    "SELECT name FROM sqlite_master WHERE type = 'table' ORDER BY name",
  ))
    if (raw.select('SELECT * FROM "${table['name']}" ORDER BY 1, 2')
        case final rows when rows.isNotEmpty)
      table['name'] as String: [
        for (final row in rows)
          {
            for (final MapEntry(:key, :value) in row.entries)
              key: _timeColumns.contains(key) && value is int && value > _now
                  ? 0
                  : _nested(key, value),
          },
      ],
};
