import 'dart:math';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/custom_proxy_names.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'path_mark.dart';

void selectGroupProxy(
  WidgetRef ref, {
  required String groupName,
  required GroupType groupType,
  required String proxyName,
}) {
  final isComputedSelected = groupType.isComputedSelected;
  if (isComputedSelected || groupType == GroupType.Selector) {
    final currentProxyName = ref.read(proxyNameProvider(groupName));
    final nextProxyName = switch (isComputedSelected) {
      true => currentProxyName == proxyName ? '' : proxyName,
      false => proxyName,
    };
    ref
        .read(proxiesActionProvider.notifier)
        .changeProxy(groupName: groupName, proxyName: nextProxyName);
    return;
  }
  dialogs.showBanner(
    currentAppLocalizations.notSelectedTip,
    level: BannerLevel.warning,
  );
}

/// Built-ins and groups have no definition, and a custom profile's own proxies
/// are the local proxies already.
bool _isAddableToLocal(Proxy proxy, {required bool isCustomProfile}) {
  return (proxy.providerName != null || !isCustomProfile) &&
      !reservedCustomProxyNames.contains(proxy.name) &&
      GroupTypeExtension.getGroupType(proxy.type) == null;
}

class ProxyCard extends ConsumerWidget {
  final String groupName;
  final Proxy proxy;
  final GroupType groupType;
  final ProxyCardType type;
  final bool fillsDelay;
  final String? testUrl;

  const ProxyCard({
    super.key,
    required this.groupName,
    required this.testUrl,
    required this.proxy,
    required this.groupType,
    required this.type,
    required this.fillsDelay,
  });

  Measure get measure => globalState.measure;

  Widget _buildProxyNameText(BuildContext context) {
    if (type == ProxyCardType.compact) {
      return SizedBox(
        height: measure.textHeight(AppTextStyle.subheadline) * 1,
        child: EmojiText(
          proxy.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTextStyle.subheadline.of(context),
        ),
      );
    } else {
      return SizedBox(
        height: measure.textHeight(AppTextStyle.subheadline) * 2,
        child: EmojiText(
          proxy.name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: AppTextStyle.subheadline.of(context),
        ),
      );
    }
  }

  Widget _buildTypeText(BuildContext context, TextStyle style) {
    return Padding(
      padding: const EdgeInsets.only(left: 12),
      child: type == ProxyCardType.loose
          ? SizedBox(
              height: measure.textHeight(AppTextStyle.footnote),
              child: _ProxyDesc(proxy: proxy, style: style),
            )
          : TooltipText(
              text: Text(
                proxy.type,
                maxLines: 1,
                style: style,
                strutStyle: _sharedLineOf(context),
              ),
            ),
    );
  }

  void _handleSelect(WidgetRef ref) {
    selectGroupProxy(
      ref,
      groupName: groupName,
      groupType: groupType,
      proxyName: proxy.name,
    );
  }

  void _handleAddToLocalProxies(WidgetRef ref) {
    final proxiesAction = ref.read(proxiesActionProvider.notifier);
    globalState.safeRun(() => proxiesAction.addToLocalProxies(proxy.name));
  }

  List<PopupMenuItem> _menuItems(
    BuildContext context,
    WidgetRef ref, {
    required bool inUse,
    required bool pinned,
    required bool addable,
    required bool hasCore,
  }) {
    final appLocalizations = context.appLocalizations;
    return [
      if (groupType == GroupType.Selector)
        PopupMenuItem(
          glyph: AppGlyphs.checkCircle,
          label: appLocalizations.select,
          checked: inUse,
          onPressed: () => _handleSelect(ref),
        )
      else if (groupType.isComputedSelected)
        PopupMenuItem(
          glyph: AppGlyphs.pin,
          label: appLocalizations.preferred,
          checked: pinned,
          onPressed: () => _handleSelect(ref),
        ),
      if (addable)
        PopupMenuItem(
          glyph: AppGlyphs.listAdd,
          label: appLocalizations.addToLocalProxies,
          onPressed: hasCore ? () => _handleAddToLocalProxies(ref) : null,
        ),
    ];
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isLoose = type == ProxyCardType.loose;
    final proxyNameText = _buildProxyNameText(context);
    final typeStyle = AppTextStyle.footnote
        .of(context)
        .copyWith(
          overflow: TextOverflow.ellipsis,
          color: context.colorScheme.onSurface.opacity80,
        );
    final typeText = _buildTypeText(context, typeStyle);
    final isGroup = GroupTypeExtension.getGroupType(proxy.type) != null;
    final details = Consumer(
      builder: (context, ref, _) {
        final status = ref.watch(
          ownPathStatusProvider(proxy.name, isGroup: isGroup),
        );
        final mark = status == null
            ? null
            : PathMark(
                proxy.name,
                isGroup: isGroup,
                status: status,
                testUrl: testUrl,
              );
        return _DelayBadge(
          proxy: proxy,
          testUrl: testUrl,
          isBelowType: isLoose,
          isFilled: fillsDelay,
          isMarked: mark != null,
          type: mark == null
              ? typeText
              : !isLoose || !isGroup
              ? mark
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    mark,
                    Flexible(
                      child: _ProxyDesc(
                        proxy: proxy,
                        style: typeStyle,
                        showsType: false,
                      ),
                    ),
                  ],
                ),
        );
      },
    );
    return Consumer(
      builder: (context, ref, _) {
        final inUse = ref.watch(
          selectedProxyNameProvider(
            groupName,
          ).select((name) => name == proxy.name),
        );
        final pinned =
            groupType.isComputedSelected &&
            ref.watch(
              proxyNameProvider(groupName).select((name) => name == proxy.name),
            );
        final isCustomProfile = ref.watch(
          currentProfileProvider.select(
            (profile) => profile?.type == ProfileType.custom,
          ),
        );
        final hasCore = ref.watch(coreHasConfigProvider);
        return ContextMenuRegion(
          menuItems: _menuItems(
            context,
            ref,
            inUse: inUse,
            pinned: pinned,
            addable: _isAddableToLocal(proxy, isCustomProfile: isCustomProfile),
            hasCore: hasCore,
          ),
          child: Card(
            radius: AppCorner.lg,
            enterActionsOnRight: true,
            key: key,
            onPressed: () => _handleSelect(ref),
            isSelected: inUse,
            padding: EdgeInsets.zero,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 4,
                    children: [
                      Expanded(child: proxyNameText),
                      if (pinned)
                        SelectionBadge(glyph: Glyphs.pin, tonal: !inUse)
                      else if (inUse)
                        const SelectionBadge(),
                    ],
                  ),
                ),
                details,
              ],
            ),
          ),
        );
      },
    );
  }
}

class _ProxyDesc extends ConsumerWidget {
  const _ProxyDesc({
    required this.proxy,
    required this.style,
    this.showsType = true,
  });

  final Proxy proxy;
  final TextStyle style;
  final bool showsType;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isGroup = GroupTypeExtension.getGroupType(proxy.type) != null;
    final nodeName = isGroup
        ? ref.watch(
            realSelectedProxyStateProvider(
              proxy.name,
            ).select((state) => state.proxyName),
          )
        : proxy.name;
    return EmojiText(
      !showsType
          ? nodeName
          : nodeName == proxy.name
          ? proxy.type
          : '${proxy.type}($nodeName)',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
  }
}

/// Eases to a new width, holding a wider one until FadeThroughBox has faded the
/// old content out.
class _BadgeWidthTween extends Tween<double> {
  _BadgeWidthTween({super.end});

  @override
  double lerp(double t) {
    final curve = end! < begin!
        ? const Interval(0.3, 1, curve: Easing.standard)
        : Easing.standard;
    return begin! + (end! - begin!) * curve.transform(t);
  }
}

TextStyle _delayStyleOf(BuildContext context) =>
    AppTextStyle.caption2.of(context, emphasized: true);

/// Text rounds its baseline within its line, so only equal lines stay level.
StrutStyle _sharedLineOf(BuildContext context) => StrutStyle.fromTextStyle(
  _delayStyleOf(context),
  height: AppTextStyle.footnote.leading / AppTextStyle.caption2.size,
  forceStrutHeight: true,
);

class _DelayBadge extends ConsumerStatefulWidget {
  const _DelayBadge({
    required this.proxy,
    required this.testUrl,
    required this.isBelowType,
    required this.isFilled,
    required this.isMarked,
    required this.type,
  });

  final Proxy proxy;
  final String? testUrl;
  final bool isBelowType;
  final bool isFilled;

  /// Whether [type] starts with a PathMark, which takes a tap over the delay.
  final bool isMarked;
  final Widget type;

  @override
  ConsumerState<_DelayBadge> createState() => _DelayBadgeState();
}

class _DelayBadgeState extends ConsumerState<_DelayBadge> {
  static const _textInset = 12.0;
  static const _padding = 5.0;

  /// How far past its inner end it still takes a tap.
  static const _reach = 14.0;

  final FocusNode _focusNode = SkipTraversalFocusNode();

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  void _handleTestCurrentDelay() {
    ref
        .read(proxiesActionProvider.notifier)
        .proxyDelayTest(widget.proxy, widget.testUrl);
  }

  ({int? delay, DelayTestPhase? phase, Proxy? unavailable}) _watchState() {
    final proxyName = widget.proxy.name;
    final testUrl = widget.testUrl;
    final unavailable = ref.watch(unavailableNodeProvider(proxyName));
    if (unavailable != null) {
      return (delay: delayTimedOutValue, phase: null, unavailable: unavailable);
    }
    return (
      delay: ref.watch(delayProvider(proxyName: proxyName, testUrl: testUrl)),
      phase: ref.watch(
        delayTestPhaseProvider(proxyName: proxyName, testUrl: testUrl),
      ),
      unavailable: null,
    );
  }

  void _explainUnavailable(Proxy node) {
    dialogs.showAlert(
      title: node.name,
      message: TextSpan(text: node.unavailable),
    );
  }

  Widget _buildUnavailableGlyph(double size) {
    return HoverTooltip(
      message: context.appLocalizations.serviceUnavailable,
      child: GlyphIcon(
        AppGlyphs.error,
        size: size,
        color: context.colorScheme.delayColor(delayTimedOutValue),
      ),
    );
  }

  Widget _buildGlyph(DelayTestPhase? phase, double size, bool canTest) {
    return switch (phase) {
      DelayTestPhase.running => ActivityIndicator(size: size),
      DelayTestPhase.queued => GlyphIcon(
        AppGlyphs.clock,
        size: size,
        color: context.colorScheme.onSurfaceVariant.opacity38,
      ),
      null => HoverTooltip(
        message: context.appLocalizations.delayTest,
        child: GlyphIcon(
          AppGlyphs.bolt,
          size: size,
          color: canTest ? null : context.colorScheme.onSurface.opacity30,
        ),
      ),
    };
  }

  Text _buildLabel(int delay) {
    return Text(
      delay > 0
          ? '$delay ms'
          : delayFailureText(delay, context.appLocalizations),
      maxLines: 1,
      style: _delayStyleOf(
        context,
      ).copyWith(color: context.colorScheme.delayColor(delay)),
      strutStyle: widget.isBelowType ? null : _sharedLineOf(context),
    );
  }

  Widget _buildTapArea({
    required VoidCallback? onTap,
    required EdgeInsets margin,
    required Widget child,
  }) {
    return Stack(
      children: [
        // The card sees this take the press; a busy badge reads as disabled.
        Positioned.fill(
          child: ExcludeSemantics(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onTap ?? () {},
            ),
          ),
        ),
        Padding(
          padding: margin,
          child: IgnorePointer(ignoring: onTap == null, child: child),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final (:delay, :phase, :unavailable) = _watchState();
    final isUnavailable = unavailable != null;
    final canTest = ref.watch(coreHasConfigProvider);
    final onTap = isUnavailable
        ? () => _explainUnavailable(unavailable)
        : canTest && phase == null
        ? _handleTestCurrentDelay
        : null;
    final isFilled = widget.isFilled;
    final isBelowType = widget.isBelowType;
    final line = globalState.measure.textHeight(AppTextStyle.footnote);
    final height = line + 2;
    // Its round end shares its center with the card's corner.
    final bottom = AppCorner.lg - height / 2;
    final edge = isFilled && !isBelowType ? bottom : _textInset - _padding;
    final glyphSize = isFilled ? height - 6 : line;
    var width = isFilled ? height : line + _padding * 2;
    var fill = isFilled
        ? context.raisedSurfaceLevel.colorOf(context.colorScheme)
        : const Color(0x00000000);
    Text? label;
    if (phase == null && delay != null) {
      if (!isUnavailable) {
        label = _buildLabel(delay);
        width = globalState.measure.computeTextSize(label).width + _padding * 2;
      }
      if (isFilled) {
        // Opaque, as easing from the circle's fill to a clear tint would flash.
        fill = Color.alphaBlend(
          context.colorScheme.delayFill(delay),
          context.surfaceLevel.colorOf(context.colorScheme),
        );
      }
    }
    final alignment = isBelowType
        ? Alignment.centerLeft
        : Alignment.centerRight;
    final surface = PressSurface(
      fill: fill,
      shape: AppShape.full,
      onPressed: onTap,
      child: OverflowBox(
        alignment: alignment,
        minWidth: 0,
        maxWidth: double.infinity,
        child: FadeThroughBox(
          alignment: alignment,
          child: Container(
            key: ValueKey((phase, label == null, isUnavailable)),
            width: width,
            height: height,
            alignment: Alignment.center,
            child:
                label ??
                (isUnavailable
                    ? _buildUnavailableGlyph(glyphSize)
                    : _buildGlyph(phase, glyphSize, canTest)),
          ),
        ),
      ),
    );
    final badge = _buildTapArea(
      onTap: onTap,
      margin: EdgeInsets.fromLTRB(
        isBelowType ? edge : _reach,
        height / 2 - 4,
        isBelowType ? _reach : edge,
        bottom,
      ),
      child: TweenAnimationBuilder(
        tween: _BadgeWidthTween(end: width),
        duration: context.motionDuration(commonDuration),
        builder: (_, width, child) =>
            SizedBox(width: width, height: height, child: child),
        child: FocusRing(
          shape: AppShape.full,
          child: Focus(
            focusNode: _focusNode,
            canRequestFocus: canTest || isUnavailable,
            child: ExcludeFocus(child: surface),
          ),
        ),
      ),
    );
    final rise = isBelowType ? line + 6 : 0.0;
    final typeHeight = !widget.isMarked
        ? line
        : isBelowType
        ? min(PathMark.size.height, rise * 2 - height)
        : PathMark.size.height;
    final type = Container(
      alignment: Alignment.bottomLeft,
      padding: EdgeInsets.only(
        right: isBelowType
            ? _textInset
            : edge + width + (isFilled ? 4 : -_padding),
        bottom: AppCorner.lg + rise - typeHeight / 2,
      ),
      child: SizedBox(height: typeHeight, child: widget.type),
    );
    final delayLayer = RepaintBoundary(
      key: const ValueKey('delay'),
      child: Align(
        alignment: isBelowType ? Alignment.bottomLeft : Alignment.bottomRight,
        child: badge,
      ),
    );
    return Actions(
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) => onTap?.call(),
        ),
      },
      child: Stack(
        fit: StackFit.expand,
        children: widget.isMarked ? [delayLayer, type] : [type, delayLayer],
      ),
    );
  }
}
