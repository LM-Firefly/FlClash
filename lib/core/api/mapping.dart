part of 'dto.dart';

CoreCapabilities capabilitiesOf(JsonMap json) => CoreCapabilities(
  implementation: json['implementation'] as String,
  version: json['version'] as String,
  proxyTypes: _strings(json['proxyTypes']).toSet(),
  transports: _strings(json['transports']).toSet(),
  ruleTypes: _strings(json['ruleTypes']).toSet(),
  ssPlugins: _strings(json['ssPlugins']).toSet(),
  congestionControllers: _strings(json['congestionControllers']).toSet(),
);

CoreMemoryStats memoryOf(JsonMap json) {
  int? count(Object? n) => n is int && n >= 0 ? n : null;
  ({int used, int limit})? budget(Object? pair) {
    if (pair case {
      'used': final int used,
      'limit': final int limit,
    } when used >= 0 && limit >= 0) {
      return (used: used, limit: limit);
    }
    return null;
  }

  final mitm = _optionalMap(json['mitm']);
  final scripts = _optionalMap(json['scripts']);
  final connections = _optionalMap(json['connections']);
  final dns = _optionalMap(json['dns']);
  final rules = _optionalMap(json['rules']);
  final process = _optionalMap(json['process']);
  final geo = _optionalMap(json['geo']);
  final runtime = _optionalMap(json['runtime']);
  return CoreMemoryStats(
    rss: count(json['rss']) ?? (throw const FormatException('Invalid rss')),
    sharedIdleBytes: count(json['sharedIdleBytes']),
    bodyBytes: budget(mitm?['bodyBytes']),
    captureBytes: budget(mitm?['captureBytes']),
    quickJsBytes: budget(scripts?['quickJsBytes']),
    quickJsSlots: budget(scripts?['quickJsSlots']),
    jqTreeBytes: budget(scripts?['jqTreeBytes']),
    jqSlots: budget(scripts?['jqSlots']),
    connections: connections == null
        ? null
        : (
            open: count(connections['open']),
            udpFlows: count(connections['udpFlows']),
            natSlots: count(connections['natSlots']),
          ),
    mainCache: budget(dns?['mainCache']),
    mainCount: count(rules?['mainCount']),
    mainTableBytes: count(rules?['mainTableBytes']),
    programEstimatedBytes: count(rules?['programEstimatedBytes']),
    providerCount: count(rules?['providerCount']),
    providerEstimatedBytes: count(rules?['providerEstimatedBytes']),
    cachedLeafCount: count(mitm?['cachedLeafCount']),
    cachedLeafDerBytes: count(mitm?['cachedLeafDerBytes']),
    recordEstimatedBytes: count(connections?['recordEstimatedBytes']),
    udpStateEstimatedBytes: count(connections?['udpStateEstimatedBytes']),
    cacheEntries: count(dns?['cacheEntries']),
    cacheStorageEstimatedBytes: count(dns?['cacheStorageEstimatedBytes']),
    fakeIpV4: budget(dns?['fakeIpV4']),
    fakeIpV6: budget(dns?['fakeIpV6']),
    fakeIpStorageEstimatedBytes: count(dns?['fakeIpStorageEstimatedBytes']),
    ipSourceBytes: count(geo?['ipSourceBytes']),
    asnSourceBytes: count(geo?['asnSourceBytes']),
    siteEstimatedBytes: count(geo?['siteEstimatedBytes']),
    siteCount: count(geo?['siteCount']),
    rssAnonBytes: count(process?['rssAnonBytes']),
    rssFileBytes: count(process?['rssFileBytes']),
    rssShmemBytes: count(process?['rssShmemBytes']),
    physicalFootprintBytes: count(process?['physicalFootprintBytes']),
    privateCommitBytes: count(process?['privateCommitBytes']),
    nativeHeapInUseBytes: count(process?['nativeHeapInUseBytes']),
    nativeHeapReservedBytes: count(process?['nativeHeapReservedBytes']),
    runtime: runtime == null
        ? null
        : (
            workers: count(runtime['workers']),
            aliveTasks: count(runtime['aliveTasks']),
            globalQueueDepth: count(runtime['globalQueueDepth']),
          ),
  );
}

Log logOf(LogEntry entry) => Log(
  logLevel: LogLevel.values.firstWhere(
    (level) => level.name == entry.level,
    orElse: () => LogLevel.info,
  ),
  payload: entry.text,
  dateTime: DateTime.fromMillisecondsSinceEpoch(entry.time),
);

DnsQuery dnsQueryOf(JsonMap json) => DnsQuery(
  id: json['id'] as int?,
  domain: json['domain'] as String,
  type: json['type'] as String,
  initiator: DnsQueryInitiator.values.asNameMap()[json['initiator']],
  upstream: json['upstream'] as String? ?? '',
  cached: json['cached'] as bool? ?? false,
  answers: _strings(json['answers']),
  rcode: json['rcode'] as String? ?? '',
  error: json['error'] as String? ?? '',
  timedOut: json['timedOut'] as bool? ?? false,
  delay: json['delay'] as int,
  time: DateTime.fromMillisecondsSinceEpoch(json['time'] as int),
);

DnsMode? _dnsModeOf(String? name) =>
    DnsMode.values.where((mode) => mode.value == name).firstOrNull;

/// A Core that sends no `decryption` still tells of a decrypted connection in a flag.
ConnectionDecryption? _decryptionOf(JsonMap json) {
  if (_optionalMap(json['decryption']) case final decryption?) {
    final outcome = DecryptionOutcome.values.asNameMap()[decryption['outcome']];
    return switch (outcome) {
      null => null,
      DecryptionOutcome.decrypted => ConnectionDecryption(outcome: outcome),
      _ => ConnectionDecryption(
        outcome: outcome,
        reason: UndecryptedReason.parse(decryption['reason'] as String?),
      ),
    };
  }
  return json['mitm'] == true
      ? const ConnectionDecryption(outcome: DecryptionOutcome.decrypted)
      : null;
}

TrackerInfo trackerOf(JsonMap json) => TrackerInfo(
  id: json['id'] as int,
  upload: json['upload'] as int,
  download: json['download'] as int,
  start: DateTime.fromMillisecondsSinceEpoch(json['start'] as int),
  metadata: Metadata(
    uid: json['uid'] as int? ?? 0,
    network: json['network'] as String,
    sourceIP: json['sourceIp'] as String,
    sourcePort: '${json['sourcePort'] as int}',
    destinationIP: json['destinationIp'] as String? ?? '',
    destinationPort: '${json['destinationPort'] as int}',
    host: json['host'] as String? ?? '',
    dnsMode: _dnsModeOf(json['dnsMode'] as String?),
    process: json['process'] as String? ?? '',
    processPath: json['processPath'] as String? ?? '',
    remoteDestination: json['remoteDestination'] as String? ?? '',
    inboundType: json['inboundType'] as String,
    destinationGeoIP: _strings(json['destinationGeoIp']),
    destinationIPASN: json['destinationAsn'] as String? ?? '',
    specialRules: json['specialRules'] as String? ?? '',
    specialProxy: json['specialProxy'] as String? ?? '',
    mitm: json['mitm'] as bool? ?? false,
    decryption: _decryptionOf(json),
  ),
  chains: _strings(json['chains']),
  rule: json['rule'] as String,
  rulePayload: json['rulePayload'] as String? ?? '',
  ruleIndex: json['ruleIndex'] as int?,
  dnsQueries: [
    for (final id in json['dnsQueries'] as List? ?? const []) id as int,
  ],
  failure: switch (_optionalMap(json['failure'])) {
    final failure? => ConnectionFailure(
      kind:
          ConnectionFailureKind.values.asNameMap()[failure['kind']] ??
          ConnectionFailureKind.other,
      message: failure['message'] as String,
    ),
    null => null,
  },
  timing: switch (_optionalMap(json['timing'])) {
    final timing? => ConnectionTiming(
      accepted: DateTime.fromMillisecondsSinceEpoch(timing['accepted'] as int),
      dnsStart: timing['dnsStart'] as int?,
      dnsEnd: timing['dnsEnd'] as int?,
      routed: timing['routed'] as int?,
      dialStart: timing['dialStart'] as int?,
      connected: timing['connected'] as int?,
      tls: timing['tls'] as int?,
      dialEnd: timing['dialEnd'] as int?,
      decrypted: timing['decrypted'] as int?,
    ),
    null => null,
  },
);

ConnectionEnd connectionEndOf(JsonMap json) => ConnectionEnd(
  reason:
      ConnectionEndReason.values.asNameMap()[json['reason']] ??
      ConnectionEndReason.error,
  endedAt: DateTime.fromMillisecondsSinceEpoch(json['endedAt'] as int),
  message: json['message'] as String? ?? '',
  noRequest: json['noRequest'] as bool? ?? false,
);

ExternalProvider providerOf(JsonMap json) => ExternalProvider(
  name: json['name'] as String,
  type: json['type'] == 'rule' ? 'Rule' : 'Proxy',
  path: json['path'] as String,
  count: json['count'] as int,
  subscriptionInfo: switch (_optionalMap(json['subscriptionInfo'])) {
    final subscription? => SubscriptionInfo(
      upload: subscription['upload'] as int,
      download: subscription['download'] as int,
      total: subscription['total'] as int,
      expire: subscription['expire'] as int,
    ),
    null => null,
  },
  vehicleType: json['vehicleType'] as String,
  updateAt: DateTime.fromMillisecondsSinceEpoch(json['updatedAt'] as int? ?? 0),
  awaitsCore: json['awaitsCore'] == true,
);

extension ExternalProviderKind on ExternalProvider {
  ProviderKind get kind =>
      type == 'Rule' ? ProviderKind.rule : ProviderKind.proxy;
}

Group? groupOf(GroupInfo info, List<Proxy> members) {
  final GroupType type;
  try {
    type = GroupType.parse(info.type);
  } on UnimplementedError {
    return null;
  }
  return Group(
    type: type,
    all: members,
    now: info.now,
    hidden: info.hidden,
    testUrl: info.testUrl.isEmpty ? null : info.testUrl,
    icon: info.icon,
    name: info.name,
  );
}
