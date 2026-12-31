import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/mitm_network.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/form/form.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/pages/editor.dart';
import 'package:fl_clash/providers/mitm.dart';
import 'package:fl_clash/providers/state.dart';
import 'package:fl_clash/views/config/dns_policy.dart';
import 'package:fl_clash/views/config/dns_server_form.dart';
import 'package:fl_clash/views/config/override.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

extension on DnsOverrideKey {
  String label(AppLocalizations l) => switch (this) {
    DnsOverrideKey.enable => l.status,
    DnsOverrideKey.listen => l.listen,
    DnsOverrideKey.listenRoutingMark => l.listenRoutingMark,
    DnsOverrideKey.useHosts => l.useHosts,
    DnsOverrideKey.useSystemHosts => l.useSystemHosts,
    DnsOverrideKey.ipv6 => 'IPv6',
    DnsOverrideKey.ipv6Timeout => l.ipv6Timeout,
    DnsOverrideKey.respectRules => l.respectRules,
    DnsOverrideKey.preferH3 => 'Prefer H3',
    DnsOverrideKey.cacheAlgorithm => l.cacheAlgorithm,
    DnsOverrideKey.cacheMaxSize => l.cacheMaxSize,
    DnsOverrideKey.enhancedMode => l.dnsMode,
    DnsOverrideKey.fakeIpRange => l.fakeipRange,
    DnsOverrideKey.fakeIpRange6 => l.fakeipRange6,
    DnsOverrideKey.fakeIpFilter => l.fakeipFilter,
    DnsOverrideKey.fakeIpFilterMode => l.fakeipFilterMode,
    DnsOverrideKey.fakeIpTtl => l.fakeipTtl,
    DnsOverrideKey.defaultNameserver => 'Default Nameserver',
    DnsOverrideKey.nameserverPolicy => 'Nameserver Policy',
    DnsOverrideKey.nameserver => 'Nameserver',
    DnsOverrideKey.fallback => 'Fallback',
    DnsOverrideKey.fallbackLazyQuery => 'Fallback Lazy Query',
    DnsOverrideKey.proxyServerNameserver => 'Proxy Server Nameserver',
    DnsOverrideKey.proxyServerNameserverPolicy =>
      'Proxy Server Nameserver Policy',
    DnsOverrideKey.directNameserver => 'Direct Nameserver',
    DnsOverrideKey.directNameserverFollowPolicy =>
      'Direct Nameserver Follow Policy',
    DnsOverrideKey.fallbackFilterGeoip => 'GeoIP',
    DnsOverrideKey.fallbackFilterGeoipCode => 'GeoIP Code',
    DnsOverrideKey.fallbackFilterGeosite => 'GeoSite',
    DnsOverrideKey.fallbackFilterIpcidr => 'IP-CIDR',
    DnsOverrideKey.fallbackFilterDomain => l.domain,
  };

  ConfigLabel? get description => switch (this) {
    DnsOverrideKey.enable => (l) => l.statusDesc,
    DnsOverrideKey.listenRoutingMark => (l) => l.listenRoutingMarkDesc,
    DnsOverrideKey.respectRules => (l) => l.respectRulesDesc,
    _ => null,
  };

  String section(AppLocalizations l) => switch (this) {
    DnsOverrideKey.enable ||
    DnsOverrideKey.listen ||
    DnsOverrideKey.listenRoutingMark ||
    DnsOverrideKey.useHosts ||
    DnsOverrideKey.useSystemHosts ||
    DnsOverrideKey.ipv6 ||
    DnsOverrideKey.ipv6Timeout ||
    DnsOverrideKey.respectRules ||
    DnsOverrideKey.preferH3 ||
    DnsOverrideKey.cacheAlgorithm ||
    DnsOverrideKey.cacheMaxSize ||
    DnsOverrideKey.enhancedMode => l.options,
    DnsOverrideKey.fakeIpRange ||
    DnsOverrideKey.fakeIpRange6 ||
    DnsOverrideKey.fakeIpFilter ||
    DnsOverrideKey.fakeIpFilterMode ||
    DnsOverrideKey.fakeIpTtl => 'Fake-IP',
    DnsOverrideKey.defaultNameserver ||
    DnsOverrideKey.nameserverPolicy ||
    DnsOverrideKey.nameserver ||
    DnsOverrideKey.fallback ||
    DnsOverrideKey.fallbackLazyQuery ||
    DnsOverrideKey.proxyServerNameserver ||
    DnsOverrideKey.proxyServerNameserverPolicy ||
    DnsOverrideKey.directNameserver ||
    DnsOverrideKey.directNameserverFollowPolicy => 'Nameserver',
    DnsOverrideKey.fallbackFilterGeoip ||
    DnsOverrideKey.fallbackFilterGeoipCode ||
    DnsOverrideKey.fallbackFilterGeosite ||
    DnsOverrideKey.fallbackFilterIpcidr ||
    DnsOverrideKey.fallbackFilterDomain => l.fallbackFilter,
  };
}

// mihomo reports `hosts` in connection metadata but rejects it as an
// enhanced-mode.
const dnsModes = [DnsMode.normal, DnsMode.fakeIp, DnsMode.redirHost];

typedef _DnsState = OverrideState<DnsOverrideKey, Dns>;

_DnsState _patchDns(PatchClashConfig config) =>
    (model: config.dns, keys: config.dnsOverrideKeys);

PatchClashConfig _setPatchDns(PatchClashConfig config, _DnsState state) =>
    config.copyWith(dns: state.model, dnsOverrideKeys: state.keys);

_DnsState _profileDns(ProfileOverrides overrides) =>
    (model: overrides.dns, keys: overrides.dnsOverrideKeys);

ProfileOverrides _setProfileDns(ProfileOverrides overrides, _DnsState state) =>
    overrides.copyWith(dns: state.model, dnsOverrideKeys: state.keys);

String _patchDnsDescription(AppLocalizations l) => l.dnsOverrideDesc;

const _mitmKeys = {
  DnsOverrideKey.nameserver: MitmNetworkKey.nameserver,
  DnsOverrideKey.defaultNameserver: MitmNetworkKey.defaultNameserver,
  DnsOverrideKey.fakeIpFilter: MitmNetworkKey.fakeIpFilter,
};

class DnsView extends OverrideView<DnsOverrideKey, Dns> {
  /// The keys written over the DNS of every subscription and file profile.
  const DnsView({super.key})
    : super(
        spec: const _DnsOverrideSpec(
          PatchOverrideTarget(
            get: _patchDns,
            set: _setPatchDns,
            description: _patchDnsDescription,
          ),
          keys: DnsOverrideKey.normalProfileKeys,
        ),
      );
}

class _DnsOverrideSpec extends OverrideSpec<DnsOverrideKey, Dns> {
  const _DnsOverrideSpec(this.target, {this.keys});

  @override
  final OverrideTarget<DnsOverrideKey, Dns> target;

  final Set<DnsOverrideKey>? keys;

  @override
  String title(AppLocalizations l) => 'DNS';

  @override
  List<DnsOverrideKey> get values =>
      keys == null ? DnsOverrideKey.values : [...?keys];

  @override
  NullStatusIllustration get illustration => NullStatusIllustration.dns;

  @override
  Dns get defaults => defaultDns;

  @override
  Dns get start => const Dns(nameserver: [], defaultNameserver: []);

  @override
  String sectionOf(DnsOverrideKey key, AppLocalizations l) => key.section(l);

  @override
  String label(DnsOverrideKey key, AppLocalizations l) => key.label(l);

  @override
  List<String> notesOf(
    WidgetRef ref,
    Iterable<DnsOverrideKey> keys,
    AppLocalizations l,
  ) {
    final takeover = ref.watch(mitmTakeoverProvider).value;
    if (takeover == null) {
      return const [];
    }
    final policy = keys.contains(DnsOverrideKey.nameserverPolicy)
        ? ref.watch(target.selectModel((dns) => dns.nameserverPolicy))
        : const ServerPolicy();
    return [
      for (final key in keys)
        if (takeover.keys[_mitmKeys[key]] case final module?)
          '${key.label(l)}: ${l.mitmChangeReplacedBy(module)}',
      for (final MapEntry(key: domain, value: module)
          in takeover.nameserverPolicy.entries)
        if (policy.servers.containsKey(domain))
          '$domain: ${l.mitmChangeReplacedBy(module)}',
    ];
  }

  @override
  ConfigLabel? description(DnsOverrideKey key) => key.description;

  @override
  OverrideField<Dns> fieldOf(DnsOverrideKey key) => switch (key) {
    DnsOverrideKey.enable => ToggleOverrideField(
      (dns) => dns.enable,
      (dns, value) => dns.copyWith(enable: value),
    ),
    DnsOverrideKey.listen => TextOverrideField(
      (dns) => dns.listen,
      (dns, value) => dns.copyWith(listen: value),
      maxLength: TextInputLimits.dnsListen,
      validator: validateListenAddress,
    ),
    DnsOverrideKey.listenRoutingMark => NumberOverrideField(
      (dns) => dns.listenRoutingMark,
      (dns, value) => dns.copyWith(listenRoutingMark: value),
    ),
    DnsOverrideKey.useHosts => ToggleOverrideField(
      (dns) => dns.useHosts,
      (dns, value) => dns.copyWith(useHosts: value),
    ),
    DnsOverrideKey.useSystemHosts => ToggleOverrideField(
      (dns) => dns.useSystemHosts,
      (dns, value) => dns.copyWith(useSystemHosts: value),
    ),
    DnsOverrideKey.ipv6 => ToggleOverrideField(
      (dns) => dns.ipv6,
      (dns, value) => dns.copyWith(ipv6: value),
    ),
    DnsOverrideKey.ipv6Timeout => NumberOverrideField(
      (dns) => dns.ipv6Timeout,
      (dns, value) => dns.copyWith(ipv6Timeout: value),
    ),
    DnsOverrideKey.respectRules => ToggleOverrideField(
      (dns) => dns.respectRules,
      (dns, value) => dns.copyWith(respectRules: value),
    ),
    DnsOverrideKey.preferH3 => ToggleOverrideField(
      (dns) => dns.preferH3,
      (dns, value) => dns.copyWith(preferH3: value),
    ),
    DnsOverrideKey.cacheAlgorithm => OptionsOverrideField(
      DnsCacheAlgorithm.values,
      (dns) => dns.cacheAlgorithm,
      (dns, value) => dns.copyWith(cacheAlgorithm: value),
    ),
    DnsOverrideKey.cacheMaxSize => NumberOverrideField(
      (dns) => dns.cacheMaxSize,
      (dns, value) => dns.copyWith(cacheMaxSize: value),
    ),
    DnsOverrideKey.enhancedMode => OptionsOverrideField(
      dnsModes,
      (dns) => dns.enhancedMode,
      (dns, value) => dns.copyWith(enhancedMode: value),
      labelOf: (mode) => mode.value,
    ),
    DnsOverrideKey.fakeIpRange => TextOverrideField(
      (dns) => dns.fakeIpRange,
      (dns, value) => dns.copyWith(fakeIpRange: value),
      maxLength: TextInputLimits.cidr,
      validator: validateCidr,
    ),
    DnsOverrideKey.fakeIpRange6 => TextOverrideField(
      (dns) => dns.fakeIpRange6,
      (dns, value) => dns.copyWith(fakeIpRange6: value),
      maxLength: TextInputLimits.cidr,
      validator: validateCidr,
    ),
    DnsOverrideKey.fakeIpFilter => ListOverrideField(
      (dns) => dns.fakeIpFilter,
      (dns, value) => dns.copyWith(fakeIpFilter: value),
      itemMaxLength: TextInputLimits.domain,
      description: (l) => l.fakeipFilterDesc,
    ),
    DnsOverrideKey.fakeIpFilterMode => OptionsOverrideField(
      FakeIpFilterMode.values,
      (dns) => dns.fakeIpFilterMode,
      (dns, value) => dns.copyWith(fakeIpFilterMode: value),
    ),
    DnsOverrideKey.fakeIpTtl => NumberOverrideField(
      (dns) => dns.fakeIpTtl,
      (dns, value) => dns.copyWith(fakeIpTtl: value),
    ),
    DnsOverrideKey.defaultNameserver => _ServersField(
      (dns) => dns.defaultNameserver,
      (dns, value) => dns.copyWith(defaultNameserver: value),
      ipOnly: true,
      description: (l) => '${l.defaultNameserverDesc}\n${l.dnsNoServersKept}',
    ),
    DnsOverrideKey.nameserverPolicy => DnsPolicyField(
      (dns) => dns.nameserverPolicy,
      (dns, value) => dns.copyWith(nameserverPolicy: value),
      description: (l) => l.nameserverPolicyDesc,
    ),
    DnsOverrideKey.nameserver => _ServersField(
      (dns) => dns.nameserver,
      (dns, value) => dns.copyWith(nameserver: value),
      byRules: true,
      description: (l) => '${l.nameserverDesc}\n${l.dnsNoServersKept}',
    ),
    DnsOverrideKey.fallback => _ServersField(
      (dns) => dns.fallback,
      (dns, value) => dns.copyWith(fallback: value),
      byRules: true,
      description: (l) => l.fallbackDesc,
    ),
    DnsOverrideKey.fallbackLazyQuery => ToggleOverrideField(
      (dns) => dns.fallbackLazyQuery,
      (dns, value) => dns.copyWith(fallbackLazyQuery: value),
    ),
    DnsOverrideKey.proxyServerNameserver => _ServersField(
      (dns) => dns.proxyServerNameserver,
      (dns, value) => dns.copyWith(proxyServerNameserver: value),
      description: (l) => l.proxyServerNameserverDesc,
    ),
    DnsOverrideKey.proxyServerNameserverPolicy => DnsPolicyField(
      (dns) => dns.proxyServerNameserverPolicy,
      (dns, value) => dns.copyWith(proxyServerNameserverPolicy: value),
      description: (l) => l.proxyServerNameserverPolicyDesc,
    ),
    DnsOverrideKey.directNameserver => _ServersField(
      (dns) => dns.directNameserver,
      (dns, value) => dns.copyWith(directNameserver: value),
      description: (l) => l.directNameserverDesc,
    ),
    DnsOverrideKey.directNameserverFollowPolicy => ToggleOverrideField(
      (dns) => dns.directNameserverFollowPolicy,
      (dns, value) => dns.copyWith(directNameserverFollowPolicy: value),
    ),
    DnsOverrideKey.fallbackFilterGeoip => ToggleOverrideField(
      (dns) => dns.fallbackFilter.geoip,
      (dns, value) => dns.copyWith.fallbackFilter(geoip: value),
    ),
    DnsOverrideKey.fallbackFilterGeoipCode => TextOverrideField(
      (dns) => dns.fallbackFilter.geoipCode,
      (dns, value) => dns.copyWith.fallbackFilter(geoipCode: value),
      maxLength: TextInputLimits.geoIpCode,
    ),
    DnsOverrideKey.fallbackFilterGeosite => ListOverrideField(
      (dns) => dns.fallbackFilter.geosite,
      (dns, value) => dns.copyWith.fallbackFilter(geosite: value),
      itemMaxLength: TextInputLimits.geoSite,
      description: (l) => l.fallbackFilterGeositeDesc,
    ),
    DnsOverrideKey.fallbackFilterIpcidr => ListOverrideField(
      (dns) => dns.fallbackFilter.ipcidr,
      (dns, value) => dns.copyWith.fallbackFilter(ipcidr: value),
      itemMaxLength: TextInputLimits.cidr,
      itemValidator: validateCidr,
      description: (l) => l.fallbackFilterIpcidrDesc,
    ),
    DnsOverrideKey.fallbackFilterDomain => ListOverrideField(
      (dns) => dns.fallbackFilter.domain,
      (dns, value) => dns.copyWith.fallbackFilter(domain: value),
      itemMaxLength: TextInputLimits.domain,
      description: (l) => l.fallbackFilterDomainDesc,
    ),
  };
}

/// The servers a subscription's are replaced with.
class _ServersField extends ValueOverrideField<Dns, List<String>> {
  const _ServersField(
    super.select,
    super.update, {
    this.byRules = false,
    this.ipOnly = false,
    required this.description,
  });

  /// Whether they go by the rules once those are respected.
  final bool byRules;
  final bool ipOnly;
  final ConfigLabel description;

  @override
  Widget build(
    OverrideModel<Dns> model, {
    required ConfigLabel title,
    required Widget leading,
  }) => Consumer(
    builder: (_, ref, _) {
      final respects = ref.watch(
        (model as OverrideTarget<DnsOverrideKey, Dns>).select(
          (state) => state.keys.contains(DnsOverrideKey.respectRules)
              ? state.model.respectRules
              : null,
        ),
      );
      return ConfigListEditItem(
        leading: leading,
        title: title,
        selector: model.selectModel(select),
        onChanged: model.modelWriter(update),
        itemMaxLength: TextInputLimits.dnsServer,
        description: description,
        itemEditor: (context, items, item) => showDnsServerForm(
          context,
          scope: DnsServerScope(
            followsRules: byRules ? respects : false,
            ipOnly: ipOnly,
          ),
          server: item,
          taken: items.toSet()..remove(item),
        ),
      );
    },
  );
}

class ProfileDnsSpec extends _DnsOverrideSpec
    with OverrideQuickEdit<DnsOverrideKey, Dns> {
  ProfileDnsSpec(int profileId, {super.keys})
    : super(
        ProfileOverrideTarget(
          profileId,
          get: _profileDns,
          set: _setProfileDns,
          issues: customProfileIssuesProvider(
            profileId,
          ).select((state) => state.dns),
        ),
      );

  @override
  String overrideYaml(Dns model, Set<DnsOverrideKey> keys) =>
      model.overrideYaml(keys);

  @override
  OverrideState<DnsOverrideKey, Dns> applyOverrideYaml(
    Dns model,
    String content,
  ) {
    final result = model.applyOverrideYaml(content);
    return (model: result.dns, keys: result.keys);
  }

  @override
  EditorSchema get schema => EditorSchema.dns;
}
