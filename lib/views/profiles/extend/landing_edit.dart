import 'package:collection/collection.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/host/landing.dart';
import 'package:fl_clash/host/run.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

typedef _Option = ({bool isGroup, LinkedProxy to, String type});

/// By the id for one of the app's own, whose name may have changed since.
typedef _Id = (bool isGroup, Object id);

_Id _idOf(LinkedProxy to, {bool isGroup = false}) =>
    (isGroup, to.proxy ?? to.name);

extension on _Option {
  _Id get id => _idOf(to, isGroup: isGroup);
}

typedef _Block = ({String label, List<_Option> options});

List<_Option> _held(
  Map<_Id, String> picks,
  List<_Block> blocks, [
  String? Function(_Option option)? conflictOf,
]) => [
  for (final block in blocks)
    for (final option in block.options)
      if (picks.containsKey(option.id) && conflictOf?.call(option) == null)
        option,
];

class LandingEditView extends ConsumerStatefulWidget {
  const LandingEditView(this.profileId, {super.key, this.editing});

  final int profileId;
  final LandingLink? editing;

  @override
  ConsumerState<LandingEditView> createState() => _LandingEditViewState();
}

class _LandingEditViewState extends ConsumerState<LandingEditView> {
  LandingLink? get _editing => widget.editing;

  late final _first = switch (_editing) {
    null => null,
    (kind: LinkKind.exit, :final key, :final to) => (
      _idOf(to),
      _idOf(LinkedProxy(name: key)),
    ),
    (:final kind, :final key, :final to) => (
      _idOf(LinkedProxy(name: key), isGroup: kind == LinkKind.group),
      _idOf(to),
    ),
  };

  /// What is picked on each side, with its name.
  late var _fronts = {if (_first case (final id, _)) id: _editing!.front};
  late var _exit = {if (_first case (_, final id)) id: _editing!.exit};
  var _query = SearchQuery('');
  final _openFronts = CollapsibleGroupsMemory();
  final _openExits = CollapsibleGroupsMemory();

  void _pickExit(_Option option, _Option? held) =>
      setState(() => _exit = {if (option != held) option.id: option.to.name});

  void _pickFront(_Option option, List<_Option> held) => setState(() {
    final joins = _editing == null && option.isGroup;
    _fronts = {
      if (joins)
        for (final other in held)
          if (other != option) other.id: other.to.name,
      if (!held.contains(option)) option.id: option.to.name,
    };
  });

  void _write(List<LandingLink> links) {
    // In the place of the edited one, so its row stays where it was.
    Map<String, LinkedProxy> placed(
      LinkKind kind,
      Map<String, LinkedProxy> others,
    ) {
      final added = {
        for (final link in links)
          if (link.kind == kind) link.key: link.to,
      };
      return {
        for (final MapEntry(:key, :value) in others.entries)
          if ((kind, key) == (_editing?.kind, _editing?.key))
            ...added
          else
            key: value,
        ...added,
      };
    }

    ref.read(profilesProvider.notifier).updateProfile(widget.profileId, (
      state,
    ) {
      final ProfileOverrides(:landingProxies, :dialerProxies, :proxyExits) =
          state.overrides;
      return state.copyWith.overrides(
        landingProxies: placed(LinkKind.group, landingProxies),
        dialerProxies: placed(LinkKind.exit, dialerProxies),
        proxyExits: placed(LinkKind.front, proxyExits),
      );
    });
    Navigator.of(context).pop();
  }

  void _handleSave(List<_Option> fronts, LinkedProxy exit) => _write([
    for (final front in fronts)
      if (front.isGroup)
        (kind: LinkKind.group, key: front.to.name, to: exit)
      else if (exit.proxy != null)
        (kind: LinkKind.front, key: front.to.name, to: exit)
      else
        (kind: LinkKind.exit, key: exit.name, to: front.to),
  ]);

  Future<void> _handleDelete() async {
    final appLocalizations = context.appLocalizations;
    final confirmed = await dialogs.confirmDelete(
      appLocalizations.deleteTip(appLocalizations.landing),
    );
    if (confirmed && mounted) {
      _write(const []);
    }
  }

  List<_Block> _blocksOf(LandingChoices? choices, List<CustomProxy>? own) {
    final appLocalizations = context.appLocalizations;
    _Option option(String name, String type, {int? id, bool isGroup = false}) =>
        (isGroup: isGroup, to: LinkedProxy(proxy: id, name: name), type: type);
    return [
      (
        label: appLocalizations.proxyGroup,
        options: [
          for (final GroupChoice(:name, :type)
              in choices?.proxyGroups ?? const [])
            option(name, GroupType.nameOf(type), isGroup: true),
        ],
      ),
      (
        label: appLocalizations.localProxies,
        options: [
          for (final proxy in own ?? const <CustomProxy>[])
            option(proxy.name, proxy.type, id: proxy.id),
        ],
      ),
      (
        label: appLocalizations.landingFromProfile,
        options: [
          for (final proxy in choices?.proxies ?? const <ProxyChoice>[])
            option(proxy.name, proxy.type),
        ],
      ),
    ];
  }

  List<LandingLink> _otherLinks(ProfileOverrides overrides) => [
    for (final link in linksOf(overrides))
      if ((link.kind, link.key) != (_editing?.kind, _editing?.key)) link,
  ];

  Widget _buildDelete() => SliverToBoxAdapter(
    child: generateSection(
      items: [
        ListItem(
          title: Text(
            context.appLocalizations.delete,
            style: TextStyle(color: context.colorScheme.error),
          ),
          onTap: _handleDelete,
        ),
      ],
    ),
  );

  List<_Option>? _matchesOf(List<_Block> blocks, List<_Option> held) =>
      _query.isEmpty
      ? null
      : [
          for (final option in blocks.expand((block) => block.options))
            if (held.contains(option) ||
                _query.matches([option.to.name, option.type]))
              option,
        ];

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final choices = ref.watch(landingChoicesProvider(widget.profileId));
    final own = ref.watch(customProxiesProvider).value;
    final overrides = ref.watch(
      profileProvider(widget.profileId).select((state) => state?.overrides),
    );
    final landings = ref.watch(landingsProvider(widget.profileId));
    final editing = _editing;
    final hasFailed = choices.hasError || landings.hasError;
    final read = choices.value;
    final isReady =
        read != null && own != null && overrides != null && landings.hasValue;
    final fronts = _blocksOf(read, own);
    final exits = fronts.sublist(1);
    final rules = !isReady
        ? null
        : LandingRules(read, _otherLinks(overrides), appLocalizations);
    final made = editing?.madeOf(landings.value);
    final exit = _held(_exit, exits).firstOrNull;
    // The edited link holds one front, which another takes the place of.
    bool holds({required bool isGroup}) =>
        editing == null && _fronts.keys.any((id) => id.$1 == isGroup);
    String? frontConflict(_Option option) {
      final fault = option.id == _first?.$1 ? made?.frontFault : null;
      return (option.isGroup
              ? rules?.ofGroup(
                  option.to.name,
                  exit?.to,
                  hasFront: holds(isGroup: false),
                )
              : rules?.ofFront(
                  option.to,
                  exit?.to,
                  hasGroups: holds(isGroup: true),
                )) ??
          (fault == LandingFault.loops && exit?.id != _first?.$2
              ? null
              : fault?.textOf(option.to.name, appLocalizations));
    }

    final heldFronts = _held(_fronts, fronts, frontConflict);
    final front = heldFronts.firstWhereOrNull((option) => !option.isGroup);
    final hasGroups = heldFronts.any((option) => option.isGroup);
    String? exitConflict(_Option option) =>
        rules?.ofExit(option.to, front?.to, hasGroups: hasGroups) ??
        (option.id == _first?.$2
            ? made?.exitFault?.textOf(option.to.name, appLocalizations)
            : null);
    final heldExit = _held(_exit, exits, exitConflict).firstOrNull;
    final lostFronts = {..._fronts}
      ..removeWhere((id, _) => heldFronts.any((it) => it.id == id));
    final canSave =
        !choices.isLoading &&
        !landings.isLoading &&
        !hasFailed &&
        heldExit != null &&
        heldFronts.isNotEmpty &&
        lostFronts.isEmpty;
    final frontMatches = _matchesOf(fronts, heldFronts);
    final exitMatches = _matchesOf(exits, [?heldExit]);
    final hasNoMatch =
        (frontMatches?.isEmpty ?? false) && (exitMatches?.isEmpty ?? false);
    return Scaffold(
      title: editing == null ? appLocalizations.add : appLocalizations.edit,
      searchState: AppBarSearchState(
        onSearch: (query) => setState(() => _query = SearchQuery(query)),
      ),
      searchInBar: true,
      confirmationAction: IconButtonData(
        glyph: AppGlyphs.check,
        onPressed: canSave ? () => _handleSave(heldFronts, heldExit.to) : null,
        tooltip: appLocalizations.save,
      ),
      body: NullStatusSwitcher(
        isLoading: !isReady && !hasFailed,
        isEmpty: hasFailed || hasNoMatch,
        isSearching: !hasFailed && hasNoMatch,
        nullStatus: NullStatus(
          label: appLocalizations.readFailed,
          illustration: NullStatusIllustration.error,
        ),
        child: rules == null
            ? const SizedBox.shrink()
            : CustomScrollView(
                slivers: [
                  SliverSections(
                    banner: const SizedBox.shrink(),
                    bottom: 16,
                    slivers: [
                      _Side(
                        title: appLocalizations.landingVia,
                        lost: lostFronts.values.join(', '),
                        held: heldFronts,
                        blocks: fronts,
                        matches: frontMatches,
                        memory: _openFronts,
                        conflictOf: frontConflict,
                        onPicked: (option) => _pickFront(option, heldFronts),
                      ),
                      _Side(
                        title: appLocalizations.landing,
                        lost: heldExit == null ? _exit.values.join() : '',
                        held: [?heldExit],
                        blocks: exits,
                        matches: exitMatches,
                        memory: _openExits,
                        conflictOf: exitConflict,
                        noteOf: (option) =>
                            rules.noteOf(option.to, hasGroups: hasGroups),
                        onPicked: (option) => _pickExit(option, heldExit),
                      ),
                      if (editing != null) _buildDelete(),
                    ],
                  ),
                ],
              ),
      ),
    );
  }
}

/// One side of the link, as long as what is unfolded in it.
class _Side extends StatelessWidget {
  const _Side({
    required this.title,
    required this.lost,
    required this.held,
    required this.blocks,
    required this.matches,
    required this.memory,
    required this.conflictOf,
    this.noteOf,
    required this.onPicked,
  });

  final String title;

  /// What was picked and is gone or no longer goes with the other side.
  final String lost;
  final List<_Option> held;
  final List<_Block> blocks;

  /// Null while nothing is searched for.
  final List<_Option>? matches;
  final CollapsibleGroupsMemory memory;
  final String? Function(_Option option) conflictOf;
  final String? Function(_Option option)? noteOf;
  final ValueChanged<_Option> onPicked;

  String _valueOf(BuildContext context, _Block block) {
    final picked = block.options.where(held.contains).toList();
    if (picked.length > 1) {
      return context.appLocalizations.selectedCount(picked.length);
    }
    return picked.firstOrNull?.to.name ?? '${block.options.length}';
  }

  Widget _buildRow(
    BuildContext context,
    _Option option, {
    bool indented = false,
  }) {
    final isPicked = held.contains(option);
    final conflict = isPicked ? null : conflictOf(option);
    final dim = conflict == null
        ? null
        : context.colorScheme.onSurface.opacity38;
    final note = conflict ?? noteOf?.call(option);
    return DecorationListItem(
      contentPadding: indented
          ? collapsibleEntryPaddingOf(context, hasTrailing: isPicked)
          : null,
      isSelected: isPicked,
      onPressed: dim != null ? null : () => onPicked(option),
      title: TooltipText(
        text: Text(
          option.to.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: dim),
        ),
      ),
      subtitle: note == null ? null : Text(note, style: TextStyle(color: dim)),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 8,
        children: [
          Text(
            option.type,
            style: context.listCaptionStyle.copyWith(color: dim),
          ),
          if (isPicked) const SelectionCheck(),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final trailing = lost.isEmpty
        ? null
        : Text(
            lost,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.listCaptionStyle.copyWith(
              color: context.colorScheme.error,
            ),
          );
    if (matches case final matches?) {
      return generateSliverSection(
        title: title,
        trailing: trailing,
        items: matches,
        itemBuilder: (option) => _buildRow(context, option),
      );
    }
    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: ListHeader(title: title, trailing: trailing),
        ),
        SliverCollapsibleGroups(
          memory: memory,
          groups: [
            for (final block in blocks)
              CollapsibleGroup(
                key: block.label,
                label: block.label,
                value: _valueOf(context, block),
                itemCount: block.options.length,
              ),
          ],
          itemBuilder: (context, group, index) =>
              _buildRow(context, blocks[group].options[index], indented: true),
        ),
      ],
    );
  }
}
