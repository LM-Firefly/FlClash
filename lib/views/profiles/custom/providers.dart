import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/features/form/form.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/profiles/custom/provider_form.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// For a name given by the app: it also keeps off the entries nothing lists, all
/// but [claimed].
Set<String> _takenNames(WidgetRef ref, int profileId, {String? claimed}) => {
  'default',
  for (final name
      in ref.read(profileProvider(profileId))?.overrides.proxyProviders.keys ??
          const <String>[])
    if (name != claimed) name,
  for (final provider in ref.read(customProxyProvidersProvider(profileId)))
    provider.name,
  for (final group
      in ref.read(proxyGroupsProvider(profileId)).value ?? const <ProxyGroup>[])
    group.name,
};

ProxyProviderOptions _optionsOf(WidgetRef ref, int profileId, String name) =>
    ref.read(profileProvider(profileId))?.overrides.proxyProviders[name] ??
    const ProxyProviderOptions();

void _handleAdd(
  BuildContext context,
  WidgetRef ref,
  int profileId,
  String source,
) {
  // An entry nothing lists is what an earlier version kept for this name.
  final isListed = ref
      .read(customProxyProvidersProvider(profileId))
      .any((provider) => provider.name == source);
  final options = isListed
      ? const ProxyProviderOptions()
      : _optionsOf(ref, profileId, source);
  showProxyProviderForm(
    context,
    profileId: profileId,
    name: uniqueLabelFor(
      source,
      fallback: context.appLocalizations.proxyProviders,
      taken: _takenNames(ref, profileId, claimed: source).contains,
    ),
    options: options.copyWith(source: source),
  );
}

List<PopupMenuItem> _addItems(
  BuildContext context,
  WidgetRef ref,
  int profileId,
  Iterable<String> sources,
) => [
  for (final (index, source) in sources.indexed)
    PopupMenuItem(
      label: source,
      section: index == 0
          ? PopupMenuSection(title: context.appLocalizations.selectProfile)
          : null,
      onPressed: () => _handleAdd(context, ref, profileId, source),
    ),
];

void _showNoProfile(BuildContext context) {
  dialogs.showAlert(
    message: TextSpan(text: context.appLocalizations.noProfileToAddTip),
  );
}

class CustomProvidersView extends ConsumerWidget {
  final int profileId;

  const CustomProvidersView(this.profileId, {super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    final (:proxy, :rule) = ref.watch(
      customReferencedProvidersProvider(profileId),
    );
    final data = ref.watch(customProfileDataProvider(profileId));
    final profiles = ref.watch(profileProvidersProvider);
    final ruleProviders = {
      for (final provider
          in ref.watch(clashProvidersProvider).value ?? const <ClashProvider>[])
        provider.label: provider,
    };
    final noProfile = profiles.isEmpty ? () => _showNoProfile(context) : null;
    List<PopupMenuItem> addItems() =>
        _addItems(context, ref, profileId, profiles.keys);
    return Scaffold(
      title: appLocalizations.providers,
      primaryAction: IconButtonData(
        glyph: AppGlyphs.addCircle,
        tooltip: appLocalizations.add,
        onPressed: noProfile,
        menuItems: noProfile == null ? addItems : null,
      ),
      body: NullStatusSwitcher(
        isEmpty: proxy.isEmpty && rule.isEmpty,
        nullStatus: NullStatus(
          label: appLocalizations.nullTip(appLocalizations.providers),
          illustration: NullStatusIllustration.proxies,
          action: PopupAnchor(
            targetBuilder: (open) => TonalButton(
              size: TonalButtonSize.bar,
              glyph: AppGlyphs.addCircle,
              label: appLocalizations.add,
              onPressed: noProfile ?? open,
            ),
            popupBuilder: (_) => PopupMenu(items: addItems()),
          ),
        ),
        child: CustomScrollView(
          slivers: [
            SliverSections(
              bottom: 16,
              slivers: [
                if (proxy.isNotEmpty)
                  generateSliverSection(
                    title: appLocalizations.proxies,
                    items: proxy,
                    itemBuilder: (provider) => _ProxyProviderItem(
                      profileId: profileId,
                      provider: provider,
                      profile: profiles[provider.source],
                    ),
                  ),
                generateSliverSection(
                  title: appLocalizations.rules,
                  items: rule,
                  itemBuilder: (name) => _RuleProviderItem(
                    name: name,
                    provider: ruleProviders[name],
                    invalid: data != null && !data.ruleProviders.contains(name),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

EdgeInsetsGeometry _rowPadding(BuildContext context, bool invalid) =>
    EdgeInsetsDirectional.only(
      start: context.listInsets.leading,
      end: invalid
          ? context.listInsets.trailing -
                MinIconButtonTheme.edgeInsetOf(context)
          : context.listInsets.leading,
    );

Widget _updateTime(BuildContext context, DateTime lastUpdateDate) =>
    LastUpdateTimeText(
      lastUpdateDate: lastUpdateDate,
      compact: true,
      style: context.listCaptionStyle,
    );

class _ProxyProviderItem extends ConsumerWidget {
  final int profileId;
  final ListedProxyProvider provider;

  /// The one it takes its nodes from, null once that is gone.
  final Profile? profile;

  const _ProxyProviderItem({
    required this.profileId,
    required this.provider,
    required this.profile,
  });

  void _handleEdit(BuildContext context, WidgetRef ref) {
    final (:name, :source, used: _) = provider;
    showProxyProviderForm(
      context,
      profileId: profileId,
      from: name,
      name: name,
      options: _optionsOf(ref, profileId, name).copyWith(source: source),
    );
  }

  Future<void> _handleDuplicate(WidgetRef ref) async {
    final (:name, :source, used: _) = provider;
    final actions = ref.read(profilesActionProvider.notifier);
    await globalState.safeRun(
      () => actions.saveProxyProvider(
        profileId,
        name: uniqueLabelFor(
          name,
          fallback: name,
          taken: _takenNames(ref, profileId).contains,
        ),
        source: source,
        options: _optionsOf(ref, profileId, name),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    final (:name, :source, :used) = provider;
    final invalid = profile == null;
    final lastUpdateDate = profile?.lastUpdateDate;
    return ContextMenuRegion(
      menuItems: [
        PopupMenuItem(
          glyph: AppGlyphs.copy,
          label: appLocalizations.copy,
          onPressed: () => _handleDuplicate(ref),
        ),
        PopupMenuItem(
          glyph: AppGlyphs.delete,
          label: appLocalizations.delete,
          danger: true,
          onPressed: () =>
              askToDeleteProxyProvider(context, ref, profileId, name),
        ),
      ],
      child: DecorationListItem(
        invalid: invalid,
        contentPadding: _rowPadding(context, invalid),
        onPressed: () => _handleEdit(context, ref),
        title: HoverTooltip(
          message: name,
          child: ChipTitle(
            title: name,
            chip: used ? null : appLocalizations.unused,
          ),
        ),
        subtitle: source == name
            ? null
            : Text(source, maxLines: 1, overflow: TextOverflow.ellipsis),
        trailing: invalid
            ? InfoMessageButton(
                message: appLocalizations.invalidProxyProvider(name),
              )
            : lastUpdateDate == null
            ? null
            : _updateTime(context, lastUpdateDate),
      ),
    );
  }
}

class _RuleProviderItem extends StatefulWidget {
  final String name;
  final ClashProvider? provider;
  final bool invalid;

  const _RuleProviderItem({
    required this.name,
    required this.provider,
    required this.invalid,
  });

  @override
  State<_RuleProviderItem> createState() => _RuleProviderItemState();
}

class _RuleProviderItemState extends State<_RuleProviderItem>
    with AutomaticKeepAliveClientMixin {
  late Future<DateTime?> _lastModified;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _lastModified = _lastModifiedOf(widget.provider);
  }

  @override
  void didUpdateWidget(_RuleProviderItem oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.provider != widget.provider) {
      _lastModified = _lastModifiedOf(widget.provider);
    }
  }

  Future<DateTime?> _lastModifiedOf(ClashProvider? provider) async {
    if (provider == null) {
      return null;
    }
    final info = await File(await provider.path).getFileInfo();
    return info?.lastModified;
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return FutureBuilder(
      future: _lastModified,
      builder: (context, snapshot) {
        final lastModified = snapshot.data;
        return DecorationListItem(
          invalid: widget.invalid,
          contentPadding: _rowPadding(context, widget.invalid),
          title: TooltipText(
            text: Text(
              widget.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          trailing: widget.invalid
              ? InfoMessageButton(
                  message: context.appLocalizations.invalidRuleSet(widget.name),
                )
              : lastModified == null
              ? null
              : _updateTime(context, lastModified),
        );
      },
    );
  }
}
