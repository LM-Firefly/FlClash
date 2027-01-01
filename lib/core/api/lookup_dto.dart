part of 'dto.dart';

enum RuleNeed { process, source, inbound, http, script }

@immutable
class NamedRule {
  final String rule;
  final String payload;

  /// From 0.
  final int? index;
  final List<RuleNeed> needs;

  const NamedRule({
    required this.rule,
    this.payload = '',
    this.index,
    this.needs = const [],
  });

  factory NamedRule.fromJson(JsonMap json) => NamedRule(
    rule: json['rule'] as String,
    payload: json['payload'] as String? ?? '',
    index: json['index'] as int?,
    needs: [
      for (final need in _strings(json['needs'])) RuleNeed.values.byName(need),
    ],
  );

  String get text => payload.isEmpty ? rule : '$rule,$payload';
}

@immutable
class RuleMatch {
  final Mode mode;

  final NamedRule? rule;

  /// From the node out to the outermost group.
  final List<String> chains;

  final String? ip;

  /// The rules taken not to match, which only a real connection can decide.
  final List<NamedRule> unknown;

  const RuleMatch({
    required this.mode,
    this.rule,
    required this.chains,
    this.ip,
    this.unknown = const [],
  });

  factory RuleMatch.fromJson(JsonMap json) => RuleMatch(
    mode: Mode.values.byName(json['mode'] as String),
    rule: json['rule'] == '' ? null : NamedRule.fromJson(json),
    chains: _strings(json['chains']),
    ip: json['ip'] as String?,
    unknown: _list(json['unknown'], NamedRule.fromJson),
  );
}

@immutable
class DnsLookup {
  /// As [DnsQuery.rcode] names it.
  final String rcode;
  final List<String> addresses;

  const DnsLookup({this.rcode = 'NOERROR', this.addresses = const []});

  factory DnsLookup.fromJson(JsonMap json) => DnsLookup(
    rcode: json['rcodeName'] as String,
    addresses: [
      for (final record in _list(json['answers'], (record) => record))
        if (record['rtype'] case _recordA || _recordAaaa)
          record['data'] as String,
    ],
  );

  static const _recordA = 1;
  static const _recordAaaa = 28;

  bool get failed => rcode != 'NOERROR';
}
