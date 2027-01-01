import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/form/form.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart' hide FileInfo;
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'member_host.dart';

typedef _Entry = ({
  MemberKind kind,
  String name,
  String title,
  String? subtitle,
  bool invalid,
});

extension on _Entry {
  Member get member => (kind: kind, name: name);
}

_Entry _named(
  MemberKind kind,
  String name,
  String? subtitle, {
  bool invalid = false,
}) =>
    (kind: kind, name: name, title: name, subtitle: subtitle, invalid: invalid);

_Entry _every(MemberKind kind, String title) => (
  kind: kind,
  name: everyMemberName,
  title: title,
  subtitle: null,
  invalid: false,
);

class _Category {
  final String label;
  final List<_Entry> entries;

  const _Category({required this.label, required this.entries});
}

class MemberPicker<M> extends ConsumerStatefulWidget {
  final MemberHost<M> host;

  const MemberPicker(this.host, {super.key});

  @override
  ConsumerState<MemberPicker<M>> createState() => _MemberPickerState<M>();
}

class _MemberPickerState<M> extends ConsumerState<MemberPicker<M>> {
  late final _host = widget.host;

  /// Picks go into the form as they are made, since closing the sheet from
  /// here saves the form without popping this page first; the list keeps to
  /// the form as it was, so a pick stays there to be undone.
  late final _origin = ref.read(_host.state);
  var _selected = <Member>[];
  var _query = SearchQuery('');
  final _openCategories = CollapsibleGroupsMemory();

  void _handleSearch(String query) {
    setState(() {
      _query = SearchQuery(query);
    });
  }

  void _handleToggle(Member member) {
    setState(() {
      _selected = [
        for (final item in _selected)
          if (item != member) item,
        if (!_selected.contains(member)) member,
      ];
    });
    var next = _origin;
    for (final kind in _host.kinds) {
      final picked = [
        for (final member in _selected)
          if (member.kind == kind) ...kind.partsOf(member.name),
      ];
      if (picked.isNotEmpty) {
        next = _host.withNames(next, kind, [
          ...{..._host.namesOf(next, kind), ...picked},
        ]);
      }
    }
    _host.notifierOf(ref).value = next;
  }

  List<_Category> _categories(AppLocalizations appLocalizations) {
    final kinds = _host.kinds;
    final filters = ref.watch(
      appSettingProvider.select((state) => state.filters),
    );
    List<_Entry> presetsMissingFrom(MemberKind kind) {
      final value = joinFilterParts(_host.namesOf(_origin, kind));
      return [
        for (final filter in filters)
          if (!filter.isAppliedTo(value))
            (
              kind: kind,
              name: filter.regex,
              title: filter.label,
              subtitle: filter.regex,
              invalid: false,
            ),
      ];
    }

    return [
      if (kinds.contains(MemberKind.proxy))
        ..._proxyCategories(appLocalizations),
      if (kinds.contains(MemberKind.provider))
        ..._providerCategories(appLocalizations),
      if (kinds.contains(MemberKind.filter))
        _Category(
          label: appLocalizations.filters,
          entries: presetsMissingFrom(MemberKind.filter),
        ),
      if (kinds.contains(MemberKind.excludeFilter))
        _Category(
          label: appLocalizations.excludeFilter,
          entries: presetsMissingFrom(MemberKind.excludeFilter),
        ),
    ];
  }

  bool _takesInEvery(MemberKind kind) =>
      _host.namesOf(_origin, kind).isNotEmpty;

  List<_Category> _proxyCategories(AppLocalizations appLocalizations) {
    final profileId = ProfileIdProvider.of(context)!.profileId;
    final proxies = _host.takenIn(_origin, MemberKind.proxy);
    final groups = ref.watch(
      customProfileDataProvider(profileId).select(
        (state) => SelectValue(state?.proxyGroups ?? const <ProxyGroup>[]),
      ),
    );
    final nodes = memberNodeTypes(ref);
    final hasProviders = ref.watch(
      customProfileDataProvider(
        profileId,
      ).select((state) => state?.addedProxyProviders.isNotEmpty ?? false),
    );
    final offered = ref.watch(
      offeredMeshOutboundsProvider(
        picked: _selected.contains((
          kind: MemberKind.proxy,
          name: tailscaleOutbound,
        )),
      ),
    );
    return [
      _Category(
        label: appLocalizations.basicStrategy,
        entries: [
          for (final target in [...RuleTarget.baseTargetNames, ...offered])
            if (!proxies.contains(target))
              _named(MemberKind.proxy, target, null),
        ],
      ),
      _Category(
        label: appLocalizations.autoInclude,
        entries: [
          if (nodes.isNotEmpty && !_takesInEvery(MemberKind.allProxies))
            _every(MemberKind.allProxies, appLocalizations.allProfileProxies),
          if (hasProviders && !_takesInEvery(MemberKind.allProviders))
            _every(
              MemberKind.allProviders,
              appLocalizations.allAddedProxyProviders,
            ),
        ],
      ),
      _Category(
        label: appLocalizations.localProxies,
        entries: [
          for (final MapEntry(key: name, value: description) in nodes.entries)
            if (!proxies.contains(name))
              _named(MemberKind.proxy, name, description),
        ],
      ),
      _Category(
        label: appLocalizations.proxyGroup,
        entries: [
          for (final item in groups.value)
            if (!proxies.contains(item.name))
              _named(MemberKind.proxy, item.name, item.type.value),
        ],
      ),
    ];
  }

  List<_Category> _providerCategories(AppLocalizations appLocalizations) {
    final profileId = ProfileIdProvider.of(context)!.profileId;
    final use = _host.takenIn(_origin, MemberKind.provider);
    final added = ref.watch(customProxyProvidersProvider(profileId));
    final profiles = ref.watch(profileProvidersProvider);
    final addedNames = {for (final provider in added) provider.name};
    return [
      _Category(
        label: appLocalizations.proxyProviders,
        entries: [
          for (final (:name, :source, used: _) in added)
            if (!use.contains(name))
              _named(
                MemberKind.provider,
                name,
                source == name ? null : source,
                invalid: !profiles.containsKey(source),
              ),
        ],
      ),
      _Category(
        label: appLocalizations.unaddedProfiles,
        entries: [
          for (final MapEntry(key: name, value: profile) in profiles.entries)
            if (!use.contains(name) && !addedNames.contains(name))
              _named(
                MemberKind.provider,
                name,
                profile.type == ProfileType.url
                    ? appLocalizations.url
                    : appLocalizations.file,
              ),
        ],
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final categories = [
      for (final category in _categories(appLocalizations))
        _Category(
          label: category.label,
          entries: category.entries
              .whereMatches(_query, (entry) => [entry.title, entry.subtitle])
              .toList(),
        ),
    ].where((category) => category.entries.isNotEmpty).toList();
    final total = categories.fold(
      0,
      (count, category) => count + category.entries.length,
    );
    return Scaffold(
      title: _host.addLabel(appLocalizations),
      searchState: _query.isNotEmpty || total >= sheetSearchMinItemCount
          ? AppBarSearchState(onSearch: _handleSearch)
          : null,
      body: Builder(
        builder: (context) => NullStatusSwitcher(
          isEmpty: categories.isEmpty,
          isSearching: _query.isNotEmpty,
          nullStatus: NullStatus(
            label: appLocalizations.noData,
            illustration: NullStatusIllustration.data,
          ),
          child: CustomScrollView(
            slivers: [
              SliverSections(
                banner: const SizedBox.shrink(),
                bottom: 16,
                slivers: [
                  if (_query.isEmpty)
                    _buildCategories(categories)
                  else
                    for (final category in categories)
                      generateSliverSection(
                        title: category.label,
                        items: category.entries,
                        itemBuilder: _buildEntry,
                      ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCategories(List<_Category> categories) {
    final selected = _selected.toSet();
    return SliverCollapsibleGroups(
      memory: _openCategories,
      groups: [
        for (final _Category(:label, :entries) in categories)
          CollapsibleGroup(
            key: label,
            label: label,
            value: switch (entries
                .where((entry) => selected.contains(entry.member))
                .length) {
              0 => '${entries.length}',
              final picked => context.appLocalizations.selectedCount(picked),
            },
            itemCount: entries.length,
          ),
      ],
      itemBuilder: (_, category, index) =>
          _buildEntry(categories[category].entries[index], indented: true),
    );
  }

  Widget _buildEntry(_Entry entry, {bool indented = false}) {
    final kind = entry.kind;
    final member = entry.member;
    final isSelected = _selected.contains(member);
    final subtitle = entry.subtitle;
    return MemoBuilder(
      inputs: [entry, isSelected, indented],
      builder: (context) => DecorationListItem(
        contentPadding: indented
            ? collapsibleEntryPaddingOf(context, hasTrailing: isSelected)
            : null,
        invalid: entry.invalid,
        isSelected: isSelected,
        onPressed: () => _handleToggle(member),
        title: TooltipText(
          text: Text(entry.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
        subtitle: switch (subtitle) {
          null => null,
          _ when kind.isFilter => FilterRegexText(subtitle),
          _ => TooltipLabel(subtitle, maxLines: 1),
        },
        trailing: isSelected ? const SelectionCheck() : null,
      ),
    );
  }
}
