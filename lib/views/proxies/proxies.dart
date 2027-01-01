import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/host/run.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/proxies/list.dart';
import 'package:fl_clash/ui/ui.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'common.dart';
import 'landing_dialog.dart';
import 'path_mark.dart';
import 'tab.dart';

class ProxiesView extends ConsumerStatefulWidget {
  const ProxiesView({super.key, this.picker = false});

  /// Leaves the bar only its search and delay test, for picking a proxy from a
  /// sheet.
  final bool picker;

  @override
  ConsumerState<ProxiesView> createState() => _ProxiesViewState();
}

class _ProxiesViewState extends ConsumerState<ProxiesView> {
  final GlobalKey<ProxiesTabViewState> _proxiesTabKey = GlobalKey();

  // The same instance on every build, so the bar changing with the current
  // group or its delay test leaves the page alone.
  late final _tabView = ProxiesTabView(key: _proxiesTabKey);

  void _updateStyle(
    ProxiesStyleProps Function(ProxiesStyleProps state) update,
  ) {
    ref.read(proxiesStyleSettingProvider.notifier).update(update);
  }

  List<PopupMenuItem> _buildMenuItems(
    BuildContext context,
    ProxiesStyleProps style, {
    required bool canTest,
  }) {
    final appLocalizations = context.appLocalizations;
    return [
      _optionsMenuItem(
        glyph: AppGlyphs.appsList,
        label: appLocalizations.style,
        section: const PopupMenuSection(),
        options: ProxiesType.values,
        value: style.type,
        textOf: (type) => type.label,
        onSelected: (type) =>
            _updateStyle((state) => state.copyWith(type: type)),
      ),
      _optionsMenuItem(
        glyph: AppGlyphs.sort,
        label: appLocalizations.sort,
        options: ProxiesSortType.values,
        value: style.sortType,
        textOf: (type) => switch (type) {
          ProxiesSortType.none => appLocalizations.defaultText,
          ProxiesSortType.delay => appLocalizations.delay,
          ProxiesSortType.name => appLocalizations.name,
        },
        isEnabled: (type) => canTest || type != ProxiesSortType.delay,
        onSelected: (type) =>
            _updateStyle((state) => state.copyWith(sortType: type)),
      ),
      _optionsMenuItem(
        glyph: AppGlyphs.dashboard,
        label: appLocalizations.layout,
        options: ProxiesLayout.values,
        value: style.layout,
        textOf: (layout) => switch (layout) {
          ProxiesLayout.tight => appLocalizations.tight,
          ProxiesLayout.standard => appLocalizations.standard,
          ProxiesLayout.loose => appLocalizations.loose,
        },
        onSelected: (layout) =>
            _updateStyle((state) => state.copyWith(layout: layout)),
      ),
      _optionsMenuItem(
        glyph: AppGlyphs.textSize,
        label: appLocalizations.size,
        options: ProxyCardType.values,
        value: style.cardType,
        textOf: (type) => type.label,
        onSelected: (type) =>
            _updateStyle((state) => state.copyWith(cardType: type)),
      ),
      if (style.type == ProxiesType.list)
        _optionsMenuItem(
          glyph: AppGlyphs.iconTile,
          label: appLocalizations.iconStyle,
          options: ProxiesIconStyle.values,
          value: style.iconStyle,
          textOf: (iconStyle) => switch (iconStyle) {
            ProxiesIconStyle.filled => appLocalizations.iconStyleFilled,
            ProxiesIconStyle.plain => appLocalizations.iconStylePlain,
            ProxiesIconStyle.hidden => appLocalizations.iconStyleHidden,
          },
          onSelected: (iconStyle) =>
              _updateStyle((state) => state.copyWith(iconStyle: iconStyle)),
        ),
      PopupMenuItem(
        glyph: AppGlyphs.eyeOff,
        label: appLocalizations.hideTimeoutProxies,
        checked: style.hideTimeoutProxies,
        section: const PopupMenuSection(),
        onPressed: () => _updateStyle(
          (state) =>
              state.copyWith(hideTimeoutProxies: !state.hideTimeoutProxies),
        ),
      ),
    ];
  }

  /// The first stays in the bar on every view; on mobile the delay test folds
  /// into the menu, except in the picker, whose bar it has to itself.
  List<IconButtonData> _groupActions({required bool canTest}) {
    final delay = IconButtonData(
      glyph: AppGlyphs.bolt,
      onPressed: canTest
          ? () => _proxiesTabKey.currentState?.delayTestCurrentGroup()
          : null,
      tooltip: context.appLocalizations.delayTest,
      isLoading: ref.watch(currentGroupDelayTestingProvider),
    );
    if (widget.picker) {
      return [delay];
    }
    final locate = IconButtonData(
      glyph: AppGlyphs.locate,
      onPressed: () => _proxiesTabKey.currentState?.scrollToGroupSelected(),
      tooltip: context.appLocalizations.scrollToSelected,
    );
    return ViewScope.isMobileOf(context) ? [locate, delay] : [delay, locate];
  }

  /// Null while no group has an exit proxy of its own.
  IconButtonData? _pathAction() {
    if (widget.picker || !ref.watch(hasGroupPathProvider)) {
      return null;
    }
    final name = ref.watch(
      proxiesTabStateProvider.select(
        (state) =>
            (state.groups.getGroup(state.currentGroupName ?? '') ??
                    state.groups.firstOrNull)
                ?.name,
      ),
    );
    if (name == null) {
      return null;
    }
    final status = ref.watch(ownPathStatusProvider(name, isGroup: true));
    final appLocalizations = context.appLocalizations;
    final colorScheme = context.colorScheme;
    return DotIconButtonData(
      glyph: AppGlyphs.send,
      tint: status?.colorOf(colorScheme) ?? colorScheme.onSurface.opacity38,
      onPressed: status == null
          ? null
          : () => showLandingDialog(name, isGroup: true),
      tooltip:
          status?.labelOf(name, appLocalizations) ??
          appLocalizations.landingNoneFor(name),
    );
  }

  void _onSearch(String value) {
    ref.read(queryProvider(QueryTag.proxies).notifier).value = value;
  }

  @override
  Widget build(BuildContext context) {
    final style = ref.watch(proxiesStyleSettingProvider);
    final isLoading = ref.watch(loadingProvider(LoadingTag.proxies));
    final profileId = ref.watch(currentProfileIdProvider);
    final isSwitching = ref.watch(
      runStateProvider.select((run) {
        final appliedId = run.applied.profileId;
        return run.applying && appliedId != null && appliedId != profileId;
      }),
    );
    final isKnown = ref.watch(groupsKnownProvider);
    final isEmpty = ref.watch(
      currentGroupsStateProvider.select((state) => state.value.isEmpty),
    );
    final failure = isEmpty ? ref.watch(groupsFailureProvider) : null;
    final canTest = ref.watch(coreHasConfigProvider);
    final picker = widget.picker;
    final isTab = style.type == ProxiesType.tab;
    final groupActions = isTab
        ? _groupActions(canTest: canTest)
        : const <IconButtonData>[];
    final path = isTab ? _pathAction() : null;
    // A third icon would split the pair off the search.
    final aside = path == null || ViewScope.isMobileOf(context) ? 0 : 1;
    return Scaffold(
      isLoading: isLoading || isSwitching || !isKnown,
      resizeToAvoidBottomInset: false,
      searchActions: groupActions.take(1).toList(),
      iconActions: [?path, ...groupActions.skip(aside)],
      actions: [
        for (final data in groupActions.take(aside))
          ElasticPress(child: AppBarActionButton(data: data)),
      ],
      menuItems: picker
          ? const []
          : _buildMenuItems(context, style, canTest: canTest),
      title: context.appLocalizations.proxies,
      searchState: AppBarSearchState(onSearch: _onSearch),
      body: switch (style.type) {
        _ when failure != null => _GroupsFailed(failure),
        _ when isEmpty && !isKnown => const SizedBox.shrink(),
        ProxiesType.tab => _tabView,
        ProxiesType.list => const ProxiesListView(),
      },
    );
  }
}

class _GroupsFailed extends StatelessWidget {
  const _GroupsFailed(this.failure);

  final Object failure;

  @override
  Widget build(BuildContext context) {
    final (label, description) = groupsFailureTexts(
      failure,
      context.appLocalizations,
    );
    return NullStatus(
      illustration: NullStatusIllustration.proxies,
      label: label,
      description: description,
    );
  }
}

PopupMenuItem _optionsMenuItem<T>({
  required Glyph glyph,
  required String label,
  required List<T> options,
  required T value,
  required String Function(T option) textOf,
  required ValueSetter<T> onSelected,
  bool Function(T option)? isEnabled,
  PopupMenuSection? section,
}) {
  return PopupMenuItem(
    glyph: glyph,
    label: label,
    section: section,
    subItems: [
      for (final option in options)
        PopupMenuItem(
          label: textOf(option),
          checked: option == value,
          onPressed: isEnabled?.call(option) ?? true
              ? () => onSelected(option)
              : null,
        ),
    ],
  );
}
