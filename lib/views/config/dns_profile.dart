import 'package:collection/collection.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/form/form.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'dns.dart';
import 'dns_policy.dart';
import 'dns_server_form.dart';
import 'override.dart';

const _serverKeys = [
  DnsOverrideKey.nameserver,
  DnsOverrideKey.directNameserver,
  DnsOverrideKey.proxyServerNameserver,
  DnsOverrideKey.defaultNameserver,
  DnsOverrideKey.fallback,
];

const _switchKeys = [
  DnsOverrideKey.ipv6,
  DnsOverrideKey.respectRules,
  DnsOverrideKey.preferH3,
  DnsOverrideKey.useHosts,
  DnsOverrideKey.useSystemHosts,
];

final _otherKeys = DnsOverrideKey.values.toSet().difference({
  DnsOverrideKey.enable,
  DnsOverrideKey.enhancedMode,
  DnsOverrideKey.fakeIpFilter,
  DnsOverrideKey.nameserverPolicy,
  ..._serverKeys,
  ..._switchKeys,
});

/// A custom profile's DNS: what it picked over the Core's defaults.
class _ProfileDns {
  _ProfileDns(this.profileId, this._state) : spec = ProfileDnsSpec(profileId);

  final int profileId;
  final ProfileDnsSpec spec;
  final _State _state;

  late final _set = _state.model.setKeys(_state.keys);

  /// The section with what each key that is not set starts from.
  late final dns = DnsOverrideKey.values
      .whereNot(sets)
      .fold(
        _state.model,
        (dns, key) => spec.fieldOf(key).reset(dns, spec.start),
      );

  bool sets(DnsOverrideKey key) => _set.contains(key);

  T valueOf<T>(DnsOverrideKey key) =>
      (spec.fieldOf(key) as ValueOverrideField<Dns, T>).select(dns);

  void put<T>(WidgetRef ref, DnsOverrideKey key, T value) {
    final field = spec.fieldOf(key) as ValueOverrideField<Dns, T>;
    spec.target.update(
      ref,
      (state) =>
          (model: field.update(state.model, value), keys: {...state.keys, key}),
    );
  }

  void drop(WidgetRef ref, DnsOverrideKey key) =>
      spec.target.update(ref, (state) => spec.withoutKeys(state, {key}));

  void putList(WidgetRef ref, DnsOverrideKey key, List<String> values) =>
      values.isEmpty && DnsOverrideKey.refusedEmpty.contains(key)
      ? drop(ref, key)
      : put(ref, key, values);

  Widget toggleRow(WidgetRef ref, DnsOverrideKey key, AppLocalizations l) =>
      ListItem.toggle(
        title: Text(spec.label(key, l)),
        value: valueOf(key),
        onChanged: (value) => put(ref, key, value),
      );

  DnsServerScope scopeOf(DnsOverrideKey key) => DnsServerScope(
    profileId: profileId,
    followsRules:
        dns.respectRules &&
        const {
          DnsOverrideKey.nameserver,
          DnsOverrideKey.nameserverPolicy,
          DnsOverrideKey.fallback,
        }.contains(key),
    ipOnly: key == DnsOverrideKey.defaultNameserver,
    inPolicy: key == DnsOverrideKey.nameserverPolicy,
    used: {
      for (final key in _serverKeys) ...valueOf<List<String>>(key),
      for (final servers in dns.nameserverPolicy.servers.values)
        ...dnsServersOf(servers),
    }.toList(),
  );

  /// Whether the names of the proxies could only be resolved through one.
  bool get resolvesProxiesByProxy {
    if (!dns.enable || dns.proxyServerNameserver.isNotEmpty) return false;
    final scope = scopeOf(DnsOverrideKey.nameserver);
    return dns.respectRules ||
        dns.nameserver.isNotEmpty &&
            dns.nameserver
                .map(DnsServer.parse)
                .every(
                  (server) =>
                      server.takesExit && scope.exitOf(server) != dnsDirect,
                );
  }

  String? footerOf(
    WidgetRef ref,
    DnsOverrideKey key,
    AppLocalizations l, [
    String? text,
  ]) => [
    ?text,
    ...spec.notesOf(ref, [key], l),
  ].join('\n').value;
}

typedef _State = OverrideState<DnsOverrideKey, Dns>;

/// Rebuilds a page for each change of the profile's DNS.
class _ProfileDnsBuilder extends ConsumerWidget {
  const _ProfileDnsBuilder({
    required this.profileId,
    required this.title,
    this.actionsOf,
    required this.builder,
  });

  final int profileId;
  final ConfigLabel title;
  final List<Widget> Function(WidgetRef ref, _ProfileDns dns)? actionsOf;
  final Widget Function(BuildContext context, WidgetRef ref, _ProfileDns dns)
  builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(
      ProfileDnsSpec(profileId).target.select((state) => state),
    );
    final dns = _ProfileDns(profileId, state);
    return Scaffold(
      title: title(context.appLocalizations),
      actions: actionsOf?.call(ref, dns) ?? const [],
      body: builder(context, ref, dns),
    );
  }
}

class ProfileDnsView extends StatelessWidget {
  const ProfileDnsView(this.profileId, {super.key});

  final int profileId;

  void _setPolicy(WidgetRef ref, _ProfileDns dns, ServerPolicy policy) =>
      policy.servers.isEmpty
      ? dns.drop(ref, DnsOverrideKey.nameserverPolicy)
      : dns.put(ref, DnsOverrideKey.nameserverPolicy, policy);

  Future<void> _handleFilter(
    BuildContext context,
    WidgetRef ref,
    _ProfileDns dns,
  ) async {
    const key = DnsOverrideKey.fakeIpFilter;
    final l = context.appLocalizations;
    final filter = dns.dns.fakeIpFilter;
    final items = await BaseNavigator.push<List<String>>(
      context,
      ListEditView(
        title: l.fakeipFilter,
        description: dns.footerOf(ref, key, l, l.fakeipFilterDesc),
        items: filter,
        itemMaxLength: TextInputLimits.domain,
        titleBuilder: Text.new,
      ),
    );
    if (items == null ||
        !context.mounted ||
        stringListEquality.equals(items, filter)) {
      return;
    }
    dns.put(ref, key, items);
  }

  Widget? _buildBanner(BuildContext context, WidgetRef ref, _ProfileDns dns) {
    final l = context.appLocalizations;
    final issues = ref.watch(dns.spec.target.issues!);
    final colors = context.colorScheme;
    final loops = dns.resolvesProxiesByProxy;
    if (issues.isEmpty && !loops) return null;
    return Column(
      children: [
        CustomIssuesBanner(issues: issues),
        if (loops)
          NoticeBanner(
            glyph: AppGlyphs.error,
            message: dns.dns.respectRules
                ? l.dnsProxyServerRequiredTip
                : l.dnsProxyServerLoopTip,
            color: colors.errorContainer,
            foregroundColor: colors.onErrorContainer,
            action: TonalButton(
              size: TonalButtonSize.compact,
              label: l.dnsSpecify,
              onPressed: () => BaseNavigator.push<void>(
                context,
                _ServerListPage(
                  profileId: profileId,
                  listKey: DnsOverrideKey.proxyServerNameserver,
                ),
              ),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return _ProfileDnsBuilder(
      profileId: profileId,
      title: (_) => 'DNS',
      actionsOf: (ref, dns) => [
        ListEditorAddAction(
          onAdd: () => editDnsPolicy(
            context,
            policy: dns.dns.nameserverPolicy,
            scope: dns.scopeOf(DnsOverrideKey.nameserverPolicy),
            onChanged: (policy) => _setPolicy(ref, dns, policy),
          ),
          onQuickEdit: () => showOverrideQuickEdit(context, ref, dns.spec),
        ),
      ],
      builder: (context, ref, dns) {
        final l = context.appLocalizations;
        final Dns(:enable, :enhancedMode, :nameserverPolicy, :nameserver) =
            dns.dns;
        final others = {..._switchKeys, ..._otherKeys, DnsOverrideKey.fallback};
        final picked = others.where(dns.sets).length;
        return CustomScrollView(
          slivers: [
            SliverSections(
              banner: _buildBanner(context, ref, dns),
              bottom: 16,
              slivers: [
                SliverToBoxAdapter(
                  child: generateSection(
                    items: [
                      dns.toggleRow(ref, DnsOverrideKey.enable, l),
                      ListItem.options(
                        title: Text(l.dnsMode),
                        options: dnsModes,
                        value: enhancedMode,
                        textBuilder: (mode) => mode.value,
                        onChanged: (mode) =>
                            dns.put(ref, DnsOverrideKey.enhancedMode, mode),
                      ),
                      if (enhancedMode == DnsMode.fakeIp)
                        PickerFormRow(
                          title: l.fakeipFilter,
                          value: dns.dns.fakeIpFilter.isEmpty
                              ? l.none
                              : l.itemsCount(dns.dns.fakeIpFilter.length),
                          onPressed: () => _handleFilter(context, ref, dns),
                        ),
                    ],
                    footer: enable ? null : l.statusDesc,
                  ),
                ),
                DnsPolicySliver(
                  title: l.dnsSpecifiedDomains,
                  policy: nameserverPolicy,
                  scope: dns.scopeOf(DnsOverrideKey.nameserverPolicy),
                  footer: dns.footerOf(
                    ref,
                    DnsOverrideKey.nameserverPolicy,
                    l,
                    nameserverPolicy.servers.length > 1
                        ? l.dnsPolicyOrderDesc
                        : null,
                  ),
                  onChanged: (policy) => _setPolicy(ref, dns, policy),
                ),
                SliverToBoxAdapter(
                  child: _ServerSection(
                    dns: dns,
                    listKey: DnsOverrideKey.nameserver,
                    title: l.dnsOtherDomains,
                    footer: nameserver.length > 1 ? l.dnsParallelDesc : null,
                  ),
                ),
                SliverToBoxAdapter(
                  child: generateSection(
                    title: l.dnsSpecifiedSeparately,
                    items: [
                      for (final key in const [
                        DnsOverrideKey.directNameserver,
                        DnsOverrideKey.proxyServerNameserver,
                        DnsOverrideKey.defaultNameserver,
                      ])
                        _ServerListRow(dns: dns, listKey: key),
                    ],
                  ),
                ),
                SliverToBoxAdapter(
                  child: generateSection(
                    items: [
                      _openRow(
                        context,
                        title: l.advancedSettings,
                        value: picked == 0 ? '' : l.settingsCount(picked),
                        page: _AdvancedPage(profileId),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

Widget _openRow(
  BuildContext context, {
  required String title,
  required String value,
  required Widget page,
}) => PickerFormRow(
  title: title,
  value: value,
  onPressed: () => BaseNavigator.push<void>(context, page),
);

({String title, String footer}) _listText(
  DnsOverrideKey key,
  AppLocalizations l,
) => switch (key) {
  DnsOverrideKey.directNameserver => (
    title: l.dnsDirectDomains,
    footer: l.directNameserverDesc,
  ),
  DnsOverrideKey.proxyServerNameserver => (
    title: l.dnsProxyServerDomains,
    footer: l.proxyServerNameserverDesc,
  ),
  DnsOverrideKey.defaultNameserver => (
    title: l.dnsServerDomains,
    footer: l.defaultNameserverDesc,
  ),
  _ => (title: 'Fallback', footer: l.fallbackDesc),
};

class _ServerListRow extends StatelessWidget {
  const _ServerListRow({required this.dns, required this.listKey});

  final _ProfileDns dns;
  final DnsOverrideKey listKey;

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final servers = dns.valueOf<List<String>>(listKey);
    return _openRow(
      context,
      title: _listText(listKey, l).title,
      value: switch (servers) {
        [] => l.notSpecified,
        [final only] => dnsServerLabel(l, only),
        _ => l.itemsCount(servers.length),
      },
      page: _ServerListPage(profileId: dns.profileId, listKey: listKey),
    );
  }
}

class _ServerListPage extends StatelessWidget {
  const _ServerListPage({required this.profileId, required this.listKey});

  final int profileId;
  final DnsOverrideKey listKey;

  @override
  Widget build(BuildContext context) => _ProfileDnsBuilder(
    profileId: profileId,
    title: (l) => _listText(listKey, l).title,
    builder: (context, _, dns) => SectionsView(
      children: [
        _ServerSection(
          dns: dns,
          listKey: listKey,
          title: context.appLocalizations.dnsServer,
          footer: _listText(listKey, context.appLocalizations).footer,
        ),
      ],
    ),
  );
}

class _ServerSection extends ConsumerWidget {
  const _ServerSection({
    required this.dns,
    required this.listKey,
    required this.title,
    this.footer,
  });

  final _ProfileDns dns;
  final DnsOverrideKey listKey;
  final String title;
  final String? footer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.appLocalizations;
    final servers = dns.valueOf<List<String>>(listKey);
    final isUnset =
        servers.isEmpty && DnsOverrideKey.refusedEmpty.contains(listKey);
    return generateSection(
      title: title,
      items: dnsServerRows(
        context,
        servers: servers,
        scope: dns.scopeOf(listKey),
        onChanged: (servers) => dns.putList(ref, listKey, servers),
      ),
      footer: dns.footerOf(
        ref,
        listKey,
        l,
        [?footer, if (isUnset) l.dnsNoServersDesc].join('\n').value,
      ),
    );
  }
}

class _AdvancedPage extends StatelessWidget {
  const _AdvancedPage(this.profileId);

  final int profileId;

  @override
  Widget build(BuildContext context) => _ProfileDnsBuilder(
    profileId: profileId,
    title: (l) => l.advancedSettings,
    builder: (context, ref, dns) {
      final l = context.appLocalizations;
      return SectionsView(
        children: [
          generateSection(
            title: l.options,
            items: [for (final key in _switchKeys) dns.toggleRow(ref, key, l)],
            footer: l.dnsFollowRulesDesc,
          ),
          generateSection(
            items: [_ServerListRow(dns: dns, listKey: DnsOverrideKey.fallback)],
          ),
          OverrideSection(
            title: l.otherSettings,
            spec: ProfileDnsSpec(profileId, keys: _otherKeys),
          ),
        ],
      );
    },
  );
}
