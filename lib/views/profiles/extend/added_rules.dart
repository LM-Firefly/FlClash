import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/error_message.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/form/form.dart';
import 'package:fl_clash/host/run.dart' show OutboundRef, ProfilePreview;
import 'package:fl_clash/models/clash_config.dart';
import 'package:fl_clash/models/config.dart' show tailscaleOutbound;
import 'package:fl_clash/models/profile.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class AddedRulesContent extends ConsumerStatefulWidget {
  const AddedRulesContent({super.key});

  @override
  ConsumerState createState() => _AddedRulesContentState();
}

class _AddedRulesContentState extends ConsumerState<AddedRulesContent> {
  var _selected = <int>{};
  late int _profileId;

  Future<OutboundPick?> _pickTarget(
    BuildContext context,
    OutboundPick current,
  ) {
    final profileId = _profileId;
    final disabled =
        (ref.read(profileDisabledRuleIdsProvider(profileId)).value ??
                const <int>[])
            .toSet();
    final exits = {
      ...customExitsOf([
        ...?ref
            .read(globalRulesProvider)
            .value
            ?.where((rule) => !disabled.contains(rule.id)),
      ]),
      if (current.exit) current.name,
    };
    return showNestedSheet<OutboundPick>(
      context,
      builder: (_) => _OutboundSheet(
        profileId: profileId,
        title: context.appLocalizations.splitStrategy,
        exits: exits,
        selectedOf: (_) => current,
      ),
    );
  }

  Future<void> _handleAddOrUpdate([Rule? rule]) async {
    final res = await showFormSheet<Rule>(
      context: context,
      props: nestedPagedSheetProps,
      builder: (_) => NestedPagedSheet(
        builder: (_) => RuleForm(rule: rule, pickTarget: _pickTarget),
      ),
    );
    if (res == null) {
      return;
    }
    ref.read(profileRulesProvider(_profileId).notifier).put(res);
  }

  void _handleQuickActions() {
    showNestedSheet<void>(
      context,
      builder: (_) => RulePresetSheet(
        onAdd: ref.read(profileRulesProvider(_profileId).notifier).putAll,
      ),
    );
  }

  void _handleSelected(int ruleId) {
    setState(() {
      _selected = {..._selected}..addOrRemove(ruleId);
    });
  }

  void _handleSelectAll() {
    final ids =
        ref
            .read(profileRulesProvider(_profileId))
            .value
            ?.map((item) => item.id)
            .toSet() ??
        const <int>{};
    setState(() {
      _selected = _selected.containsAll(ids) ? {} : ids;
    });
  }

  Future<void> _handleDelete() async {
    final appLocalizations = context.appLocalizations;
    final confirmed = await dialogs.confirmDelete(
      appLocalizations.deleteMultipTip(appLocalizations.rule),
    );
    if (!confirmed || !mounted) {
      return;
    }
    ref.read(profileRulesProvider(_profileId).notifier).delAll(_selected);
    setState(() {
      _selected = {};
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _profileId = ProfileIdProvider.of(context)!.profileId;
  }

  Widget _buildRuleItem(
    List<Rule> rules,
    int index,
    List<String> meshOutbounds,
    Set<String>? names,
  ) {
    final rule = rules[index];
    return ReorderDragStartListener(
      key: ObjectKey(rule),
      index: index,
      child: ItemPositionProvider(
        position: ItemPosition.get(index, rules.length),
        child: Container(
          margin: context.listInsets.page(),
          child: RuleItem(
            isEditing: _selected.isNotEmpty,
            isSelected: _selected.contains(rule.id),
            rule: rule,
            invalidMessageOf: (rule) =>
                names == null ||
                    rule.customExit ||
                    outboundDefined(
                      rule.ruleTarget ?? '',
                      defined: names,
                      mesh: meshOutbounds,
                    )
                ? null
                : context.appLocalizations.invalidPolicy(rule.ruleTarget ?? ''),
            onSelected: () {
              _handleSelected(rule.id);
            },
            onEdit: (rule) {
              _handleAddOrUpdate(rule);
            },
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    _profileId = ProfileIdProvider.of(context)!.profileId;
    final addedRules = ref.watch(profileRulesProvider(_profileId)).value ?? [];
    final meshOutbounds = ref.watch(meshOutboundsProvider);
    final outbounds = _watchOutbounds(ref, _profileId);
    final names = outbounds == null ? null : _namesOf(outbounds);
    return PopGuard(
      onPop: _selected.isEmpty
          ? null
          : (_) {
              setState(() {
                _selected = {};
              });
              return false;
            },
      child: SliverMainAxisGroup(
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: context.listInsets.page(),
              child: ListHeader(
                title: appLocalizations.addedRules,
                caption: appLocalizations.addedRulesAfterScript,
                actions: [
                  if (_selected.isNotEmpty) ...[
                    IconButtonData(
                      glyph: AppGlyphs.delete,
                      tooltip: appLocalizations.delete,
                      onPressed: _handleDelete,
                    ),
                    IconButtonData(
                      glyph: AppGlyphs.selectAll,
                      tooltip: appLocalizations.selectAll,
                      onPressed: _handleSelectAll,
                    ),
                  ] else ...[
                    IconButtonData(
                      glyph: AppGlyphs.rulePresets,
                      tooltip: appLocalizations.quickActions,
                      onPressed: _handleQuickActions,
                    ),
                    IconButtonData(
                      glyph: AppGlyphs.addCircle,
                      tooltip: appLocalizations.add,
                      onPressed: _handleAddOrUpdate,
                    ),
                  ],
                ],
              ),
            ),
          ),
          SliverPrismReorderableList(
            itemCount: addedRules.length,
            itemBuilder: (_, index) =>
                _buildRuleItem(addedRules, index, meshOutbounds, names),
            proxyDecorator: (child, index, animation) => commonProxyDecorator(
              _buildRuleItem(addedRules, index, meshOutbounds, names),
              index,
              animation,
            ),
            prototypeItem: ruleRowPrototype,
            onReorderItem: ref
                .read(profileRulesProvider(_profileId).notifier)
                .order,
          ),
          if (addedRules.isEmpty)
            SliverPadding(
              padding: context.listInsets.page(),
              sliver: SliverToBoxAdapter(
                child: generateGroup([
                  ListItem(
                    title: Text(appLocalizations.addRule),
                    onTap: _handleAddOrUpdate,
                  ),
                ]),
              ),
            ),
        ],
      ),
    );
  }
}

bool _runsScript(Profile? profile) =>
    profile?.type != ProfileType.custom && profile?.scriptId != null;

/// A custom profile has no profile file: its own groups, the app proxies they
/// name and its own rules stand in.
ProfilePreview? _watchOutbounds(WidgetRef ref, int profileId) {
  if (ref.watch(
    profileProvider(
      profileId,
    ).select((state) => state?.type == ProfileType.custom),
  )) {
    final data = ref.watch(customProfileDataProvider(profileId));
    final proxies = ref.watch(customNamedProxiesProvider(profileId));
    if (data == null || proxies == null) {
      return null;
    }
    return ProfilePreview(
      proxyGroups: [
        for (final group in data.proxyGroups)
          OutboundRef(name: group.name, type: group.type.value),
      ],
      proxies: [
        for (final proxy in proxies)
          OutboundRef(name: proxy.name, type: proxy.type),
      ],
    );
  }
  return ref.watch(sourcePreviewProvider(profileId)).value;
}

String? _watchFallback(WidgetRef ref, int profileId) =>
    ref.watch(
      profileProvider(
        profileId,
      ).select((state) => state?.type == ProfileType.custom),
    )
    ? matchTargetOf(
        ref.watch(profileRulesProvider(profileId)).value ?? const [],
      )
    : ref.watch(profileMatchTargetProvider(profileId)).value;

Set<String> _namesOf(ProfilePreview outbounds) => {
  for (final item in outbounds.proxyGroups) item.name,
  for (final item in outbounds.proxies) item.name,
};

class _OutboundSheet extends ConsumerWidget {
  final int profileId;
  final String title;
  final OutboundPick? Function(WidgetRef ref) selectedOf;

  /// The exit being mapped, whose default then leads the sheet.
  final String? exit;
  final Iterable<String> exits;

  const _OutboundSheet({
    required this.profileId,
    required this.title,
    required this.selectedOf,
    this.exit,
    this.exits = const [],
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    final exit = this.exit;
    const defaultPick = (name: '', exit: false);
    final outbounds = ref.watch(profileProvider(profileId).select(_runsScript))
        ? ref.watch(sourcePreviewProvider(profileId))
        : const AsyncData<ProfilePreview?>(null);
    if (outbounds case AsyncError(:final error)) {
      return Scaffold(
        title: title,
        body: NullStatus(
          label: appLocalizations.scriptFailed,
          description: userFacingErrorMessage(error, appLocalizations),
          illustration: NullStatusIllustration.error,
          action: exit == null
              ? null
              : TonalButton(
                  size: TonalButtonSize.bar,
                  label: appLocalizations.exitDefault,
                  onPressed: () => Navigator.of(context).pop(defaultPick),
                ),
        ),
      );
    }
    final preview = _watchOutbounds(ref, profileId);
    final fallback = _watchFallback(ref, profileId);
    final groups = preview?.proxyGroups ?? const [];
    final proxies = preview?.proxies ?? const [];
    final groupTypes = {
      for (final item in groups) item.name: GroupType.nameOf(item.type),
    };
    final proxyTypes = {for (final item in proxies) item.name: item.type};
    OutboundPick outbound(String name) => (name: name, exit: false);
    final offered = ref.watch(
      offeredMeshOutboundsProvider(
        picked: selectedOf(ref) == outbound(tailscaleOutbound),
      ),
    );
    return SelectionSheet<OutboundPick>(
      title: title,
      foldsSections: true,
      sections: [
        if (exit != null)
          SelectionSection(
            items: const [defaultPick],
            subtitleBuilder: (_, _) =>
                groupTypes.containsKey(exit) || proxyTypes.containsKey(exit)
                ? exit
                : fallback,
          ),
        SelectionSection(
          label: appLocalizations.basicStrategy,
          items: [
            for (final name in RuleTarget.ruleTargetNames)
              if (!groupTypes.containsKey(name)) outbound(name),
            ...offered.map(outbound),
          ],
        ),
        SelectionSection(
          label: appLocalizations.ruleTarget,
          items: groupTypes.keys.map(outbound).toList(),
          subtitleBuilder: (_, item) => groupTypes[item.name] ?? '',
        ),
        SelectionSection(
          label: appLocalizations.proxies,
          items: proxyTypes.keys.map(outbound).toList(),
          subtitleBuilder: (_, item) => proxyTypes[item.name] ?? '',
        ),
        if (exits.isNotEmpty)
          SelectionSection(
            label: appLocalizations.existingExits,
            items: [for (final name in exits) (name: name, exit: true)],
          ),
      ],
      labelBuilder: (item) =>
          item.name.isEmpty ? appLocalizations.exitDefault : item.name,
      selectedOf: selectedOf,
      onSelected: (item) => Navigator.of(context).pop(item),
      loadingStatus: outbounds is AsyncLoading
          ? const NullStatus(illustration: NullStatusIllustration.proxies)
          : null,
    );
  }
}

/// The custom exits of the rules a profile runs.
Set<String> watchExits(WidgetRef ref, int profileId) {
  final own = ref.watch(profileRulesProvider(profileId)).value ?? const [];
  final global = ref.watch(globalRulesProvider).value ?? const [];
  final disabled =
      (ref.watch(profileDisabledRuleIdsProvider(profileId)).value ??
              const <int>[])
          .toSet();
  return customExitsOf([
    ...own,
    ...global.where((rule) => !disabled.contains(rule.id)),
  ]);
}

class ExitsSection extends ConsumerWidget {
  final int? profileId;
  final Set<String>? policies;

  const ExitsSection(int this.profileId, {super.key}) : policies = null;

  const ExitsSection.module(
    this.profileId, {
    super.key,
    required Set<String> this.policies,
  });

  Future<void> _handleSelect(
    BuildContext context,
    WidgetRef ref,
    int profileId,
    String exit,
  ) async {
    final pick = await showNestedSheet<OutboundPick>(
      context,
      builder: (_) => _OutboundSheet(
        profileId: profileId,
        title: exit,
        exit: exit,
        selectedOf: (ref) => (
          name: ref.watch(
            profileProvider(
              profileId,
            ).select((state) => state?.exitTargets[exit] ?? ''),
          ),
          exit: false,
        ),
      ),
    );
    final res = pick?.name;
    if (res == null || !context.mounted) {
      return;
    }
    ref.read(profilesProvider.notifier).updateProfile(profileId, (state) {
      final exitTargets = {...state.exitTargets}..remove(exit);
      return state.copyWith(
        exitTargets: res.isEmpty ? exitTargets : {...exitTargets, exit: res},
      );
    });
    // The extension page has its own apply button; a module's page has none.
    if (policies != null) {
      ref.read(setupActionProvider.notifier).applyProfileLater();
    }
  }

  Widget _buildExit(
    BuildContext context,
    WidgetRef ref, {
    required int? profileId,
    required String exit,
    required String? target,
    required Set<String>? names,
    required String? fallback,
  }) {
    bool usable(String? name) =>
        name != null &&
        outboundDefined(
          name,
          defined: names!,
          mesh: ref.watch(meshOutboundsProvider),
        );
    final invalid = names != null && target != null && !usable(target);
    final value = target ?? context.appLocalizations.exitDefault;
    final onTap = profileId == null
        ? null
        : () {
            _handleSelect(context, ref, profileId, exit);
          };
    if (policies != null) {
      final row = ListItem(
        title: Text(exit),
        onTap: onTap,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: TooltipLabel(
                value,
                style: context.listValueStyle.copyWith(
                  color: invalid ? context.colorScheme.error : null,
                ),
                maxLines: 1,
              ),
            ),
            const GlyphIcon(AppGlyphs.chevronForward),
          ],
        ),
      );
      return profileId == null ? Opacity(opacity: 0.38, child: row) : row;
    }
    final actual = names == null || target != null
        ? null
        : names.contains(exit)
        ? exit
        : usable(fallback)
        ? fallback
        : null;
    return ListItem(
      title: Text(exit),
      subtitle: actual == null ? null : Text(actual),
      trailing: Text(
        value,
        style: AppTextStyle.subheadline
            .of(context)
            .toJetBrainsMono
            .copyWith(
              color: invalid
                  ? context.colorScheme.error
                  : context.colorScheme.tertiary,
            ),
      ),
      onTap: onTap,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final exits = policies ?? watchExits(ref, this.profileId!);
    if (exits.isEmpty) {
      return const SizedBox.shrink();
    }
    final appLocalizations = context.appLocalizations;
    final profileId = this.profileId;
    final profile = profileId == null
        ? null
        : ref.watch(profileProvider(profileId));
    final outbounds = profileId == null
        ? null
        : _watchOutbounds(ref, profileId);
    final names = outbounds == null ? null : _namesOf(outbounds);
    final fallback = profileId == null ? null : _watchFallback(ref, profileId);
    return generateSection(
      title: appLocalizations.outboundExit,
      footer: policies == null
          ? null
          : profile == null
          ? appLocalizations.tailnetProxyNoProfile
          : appLocalizations.currentProfileOnly(profile.realLabel),
      items: [
        for (final exit in exits)
          _buildExit(
            context,
            ref,
            profileId: profileId,
            exit: exit,
            target: profile?.exitTargets[exit],
            names: names,
            fallback: fallback,
          ),
      ],
    );
  }
}

class GlobalRulesContent extends ConsumerWidget {
  const GlobalRulesContent({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profileId = ProfileIdProvider.of(context)!.profileId;
    final rules = ref.watch(globalRulesProvider).value ?? const <Rule>[];
    final disabled =
        (ref.watch(profileDisabledRuleIdsProvider(profileId)).value ??
                const <int>[])
            .toSet();
    void handleEnabled(int ruleId, bool enabled) {
      final notifier = ref.read(
        profileDisabledRuleIdsProvider(profileId).notifier,
      );
      if (enabled) {
        notifier.del(ruleId);
      } else {
        notifier.put(ruleId);
      }
    }

    return SliverPadding(
      padding: context.listInsets.page(),
      sliver: SliverMainAxisGroup(
        slivers: [
          SliverToBoxAdapter(
            child: ListHeader(title: context.appLocalizations.globalRules),
          ),
          SliverPrismList(
            prototypeItem: ruleRowPrototype,
            itemCount: rules.length,
            itemBuilder: (_, index) {
              final rule = rules[index];
              return ItemPositionProvider(
                key: ValueKey(rule.id),
                position: ItemPosition.get(index, rules.length),
                child: RuleItem(
                  rule: rule,
                  toggle: (
                    value: !disabled.contains(rule.id),
                    onChanged: (enabled) => handleEnabled(rule.id, enabled),
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}
