import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/dashboard/layout.dart';
import 'package:fl_clash/views/dashboard/style.dart';
import 'package:fl_clash/views/proxies/common.dart';
import 'package:fl_clash/views/proxies/proxies.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'card.dart';
import 'connections_table.dart';
import 'empty.dart';

const _stackedIcons = 4;

/// The inset of a block's corner, so the icon tile inside it is concentric.
const _blockInset = 10.0;

/// The proxies page stays mounted under the dashboard and filters by the same
/// query, so the sheet searches on its own and hands the page's query back.
Future<void> showProxiesSheet(BuildContext context, {String? groupName}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  if (groupName != null) {
    container
        .read(proxiesActionProvider.notifier)
        .updateCurrentGroupName(groupName);
  }
  final query = queryProvider(QueryTag.proxies);
  final pageQuery = container.read(query);
  container.read(query.notifier).value = '';
  await showNestedSheet<void>(
    context,
    builder: (_) => const ProxiesView(picker: true),
  );
  container.read(query.notifier).value = pageQuery;
}

/// Drawn in the proportions of the proxies page's group header, always
/// filled: the icon style chosen there is that page's own, and the dashboard
/// would look bare without icons.
class _GroupIcon extends StatelessWidget {
  const _GroupIcon({
    required this.group,
    required this.size,
    required this.radius,
    this.ring,
  });

  final Group group;
  final double size;
  final double radius;
  final Color? ring;

  static const _inset = 0.15;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final ring = this.ring;
    final inset = size * _inset;
    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(inset),
      clipBehavior: Clip.antiAlias,
      decoration: ShapeDecoration(
        color: DashboardColors.of(context).tone2,
        shape: AppShape.all(radius).copyWith(
          side: ring == null
              ? BorderSide.none
              : BorderSide(
                  color: ring,
                  width: 3,
                  strokeAlign: BorderSide.strokeAlignOutside,
                ),
        ),
      ),
      child: Center(
        child: IconTheme.merge(
          data: IconThemeData(
            size: size - inset * 2,
            color: colorScheme.onSurfaceVariant,
          ),
          child: CommonTargetIcon(
            src: group.icon,
            fallback: GroupMonogram(group.name),
          ),
        ),
      ),
    );
  }
}

class _SelectedName extends ConsumerWidget {
  const _SelectedName({required this.group});

  final Group group;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = ref.watch(selectedProxyNameProvider(group.name)) ?? '';
    return EmojiText(
      name.isEmpty ? '—' : name,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: DashboardText.label(context),
    );
  }
}

class _TimeoutChip extends ConsumerWidget {
  const _TimeoutChip({required this.groups});

  final List<Group> groups;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    var timedOut = 0;
    for (final group in groups) {
      final delay = ref.watch(
        delayProvider(proxyName: group.name, testUrl: group.testUrl),
      );
      if (delay != null && delay < 0) {
        timedOut++;
      }
    }
    if (timedOut == 0) {
      return const SizedBox.shrink();
    }
    return DashboardChip(
      label: context.appLocalizations.groupTimeoutCount(timedOut),
      tone: DashboardChipTone.warn,
    );
  }
}

typedef _EmptyTexts = ({String title, String? reason, bool failed});

_EmptyTexts _emptyTextsOf(BuildContext context, WidgetRef ref) {
  final appLocalizations = context.appLocalizations;
  final failure = ref.watch(groupsFailureProvider);
  if (failure != null) {
    final (title, reason) = groupsFailureTexts(failure, appLocalizations);
    return (title: title, reason: reason, failed: true);
  }
  final isDirect = ref.watch(
    patchClashConfigProvider.select((state) => state.mode == Mode.direct),
  );
  return (
    title: appLocalizations.nullTip(appLocalizations.proxyGroup),
    reason: _hasNoProfile(ref)
        ? appLocalizations.proxyGroupsAfterProfile
        : isDirect
        ? appLocalizations.proxyGroupsNotInDirect
        : null,
    failed: false,
  );
}

class _GroupsEmpty extends ConsumerWidget {
  const _GroupsEmpty();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (:title, :reason, failed: _) = _emptyTextsOf(context, ref);
    return DashboardEmptyPanel(
      glyph: AppGlyphs.nodeGroup,
      title: title,
      reason: reason,
    );
  }
}

bool _hasNoProfile(WidgetRef ref) =>
    ref.watch(currentProfileProvider.select((profile) => profile == null));

/// Null until they are known, which is not the same as there being none.
List<Group>? _knownGroups(WidgetRef ref) {
  if (_hasNoProfile(ref)) return const [];
  return ref.watch(groupsKnownProvider)
      ? ref.watch(visibleGroupsStateProvider).value
      : null;
}

class ProxyGroupsCard extends ConsumerWidget {
  const ProxyGroupsCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final density = DashboardDensityScope.of(context);
    if (!density.isDesktop) {
      return const ProxyGroupsSummaryCard();
    }
    final compact = density.isCompact;
    final scale = DashboardDensityScope.scaleOf(context);
    final known = _knownGroups(ref);
    final isEmpty = known != null && known.isEmpty;
    final padding = dashboardCardPadding(density);
    final tileHeight = (compact ? 52 : 60) * scale;
    final tileGap = compact ? 6.0 : 8.0;
    return DashboardCard(
      semanticLabel: context.appLocalizations.proxyGroup,
      padding: padding.copyWith(bottom: 0),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final tiles = _GroupTiles(
            groups: known,
            columns: _GroupTiles.columnsFor(
              constraints.maxWidth,
              scale: scale,
              gap: tileGap,
            ),
            height: tileHeight,
            gap: tileGap,
            iconSize: tileHeight - _blockInset * 2,
            bottom: padding.bottom,
          );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _GroupsHeader(groups: known ?? const [], count: true),
              SizedBox(
                height:
                    (isEmpty
                        ? connectionsTableBodyTop(density, scale)
                        : connectionsTableTop(density, scale)) -
                    padding.top -
                    DashboardCardHeader.height * scale,
              ),
              Expanded(child: isEmpty ? const _GroupsEmpty() : tiles),
            ],
          );
        },
      ),
    );
  }
}

typedef _FigureMetrics = ({AppTextStyle style, double icon});

_FigureMetrics _figureMetricsOf(DashboardDensity density) => density.isCompact
    ? (style: AppTextStyle.largeTitle, icon: 34)
    : (style: AppTextStyle.display, icon: 40);

class _GroupsHeader extends StatelessWidget {
  const _GroupsHeader({required this.groups, this.count = false});

  final List<Group> groups;
  final bool count;

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final mobile = !DashboardDensityScope.of(context).isDesktop;
    return DashboardCardHeader(
      glyph: AppGlyphs.nodeGroup,
      title: appLocalizations.proxyGroup,
      chevron: mobile && groups.isNotEmpty,
      leading: [
        if (count && groups.isNotEmpty)
          Tooltip(
            message: appLocalizations.groupCount(groups.length),
            child: DashboardChip(label: '${groups.length}'),
          ),
        _TimeoutChip(groups: groups),
      ],
      trailing: [
        if (!mobile)
          Transform.translate(
            offset: const Offset(8, 0),
            child: DashboardIconButton(
              glyph: AppGlyphs.chevronForward,
              tooltip: appLocalizations.proxyGroup,
              onPressed: groups.isEmpty
                  ? null
                  : () => showProxiesSheet(context),
            ),
          ),
      ],
    );
  }
}

class _GroupsFigure extends StatelessWidget {
  const _GroupsFigure({required this.groups, required this.metrics});

  final List<Group> groups;
  final _FigureMetrics metrics;

  @override
  Widget build(BuildContext context) {
    final count = Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: '${groups.length}',
            style: DashboardText.figure(context, metrics.style),
          ),
          TextSpan(
            text: ' ${context.appLocalizations.groupCountUnit}',
            style: DashboardText.unit(context),
          ),
        ],
      ),
      maxLines: 1,
    );
    return DashboardCappedRow(
      start: count,
      end: _IconStack(groups: groups, size: metrics.icon),
    );
  }
}

class _IconStack extends StatelessWidget {
  const _IconStack({required this.groups, required this.size});

  final List<Group> groups;
  final double size;

  @override
  Widget build(BuildContext context) {
    final shown = groups.take(_stackedIcons).toList();
    final rest = groups.length - shown.length;
    return _Stacked(
      size: size,
      children: [
        for (final group in shown)
          _GroupIcon(
            group: group,
            size: size,
            radius: DashboardCorner.badge,
            ring: DashboardColors.of(context).card,
          ),
        if (rest > 0)
          _BlankIcon(
            size: size,
            child: Center(
              child: Text(
                '+$rest',
                style: AppTextStyle.caption1
                    .of(context, emphasized: true)
                    .toTabular
                    .copyWith(color: context.colorScheme.onSurfaceVariant),
              ),
            ),
          ),
      ],
    );
  }
}

class _Stacked extends StatelessWidget {
  const _Stacked({required this.size, required this.children});

  static const _overlap = 8.0;

  final double size;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: children.length * size - (children.length - 1) * _overlap,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          for (final (index, child) in children.indexed)
            PositionedDirectional(
              start: index * (size - _overlap),
              child: child,
            ),
        ],
      ),
    );
  }
}

class _BlankIcon extends StatelessWidget {
  const _BlankIcon({required this.size, this.child});

  final double size;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final colors = DashboardColors.of(context);
    return Container(
      width: size,
      height: size,
      decoration: ShapeDecoration(
        color: colors.tone,
        shape: AppShape.all(DashboardCorner.badge).copyWith(
          side: BorderSide(
            color: colors.card,
            width: 3,
            strokeAlign: BorderSide.strokeAlignOutside,
          ),
        ),
      ),
      child: child,
    );
  }
}

class _GroupTiles extends StatelessWidget {
  const _GroupTiles({
    required this.groups,
    required this.columns,
    required this.height,
    required this.gap,
    required this.iconSize,
    required this.bottom,
  });

  final List<Group>? groups;
  final int columns;
  final double height;
  final double gap;
  final double iconSize;
  final double bottom;

  static const _minTileWidth = 172.0;
  static const _placeholderRows = 2;

  static int columnsFor(
    double width, {
    required double scale,
    required double gap,
  }) => width >= _minTileWidth * scale * 2 + gap ? 2 : 1;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final groups = this.groups;
        final count = groups?.length ?? columns * _placeholderRows;
        final rows = (count / columns).ceil();
        final overflows =
            rows * height + (rows - 1) * gap + bottom > constraints.maxHeight;
        final grid = GridView.builder(
          padding: EdgeInsets.only(bottom: bottom),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            mainAxisSpacing: gap,
            crossAxisSpacing: gap,
            mainAxisExtent: height,
          ),
          itemCount: count,
          itemBuilder: (context, index) => groups == null
              ? _GroupTileSkeleton(iconSize: iconSize)
              : _GroupTile(
                  group: groups[index],
                  iconSize: iconSize,
                  onTap: () =>
                      showProxiesSheet(context, groupName: groups[index].name),
                ),
        );
        return overflows ? DashboardFadeOut(child: grid) : grid;
      },
    );
  }
}

class _GroupTile extends StatelessWidget {
  const _GroupTile({
    required this.group,
    required this.iconSize,
    required this.onTap,
  });

  final Group group;
  final double iconSize;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return DashboardBlock(
      radius: DashboardCorner.block,
      padding: const EdgeInsetsDirectional.fromSTEB(_blockInset, 0, 14, 0),
      onTap: onTap,
      semanticLabel: group.name,
      child: Row(
        spacing: 12,
        children: [
          _GroupIcon(
            group: group,
            size: iconSize,
            radius: DashboardCorner.block - _blockInset,
          ),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                EmojiText(
                  group.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: DashboardText.rowTitle(context),
                ),
                _SelectedName(group: group),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _GroupTileSkeleton extends StatelessWidget {
  const _GroupTileSkeleton({required this.iconSize});

  final double iconSize;

  @override
  Widget build(BuildContext context) {
    return DashboardBlock(
      radius: DashboardCorner.block,
      padding: const EdgeInsetsDirectional.fromSTEB(_blockInset, 0, 14, 0),
      child: Row(
        spacing: 12,
        children: [
          SkeletonPill(
            width: iconSize,
            height: iconSize,
            corner: DashboardCorner.block - _blockInset,
          ),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SkeletonText(width: 88, style: DashboardText.rowTitle(context)),
                SkeletonText(width: 56, style: DashboardText.label(context)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _GroupsFigureSkeleton extends StatelessWidget {
  const _GroupsFigureSkeleton({required this.metrics});

  final _FigureMetrics metrics;

  @override
  Widget build(BuildContext context) {
    return DashboardCappedRow(
      start: Align(
        alignment: AlignmentDirectional.centerStart,
        heightFactor: 1,
        child: SkeletonText(
          width: metrics.style.size * 1.5,
          style: DashboardText.figure(context, metrics.style),
        ),
      ),
      end: SkeletonPill(
        width: metrics.icon * 2,
        height: metrics.icon,
        corner: DashboardCorner.badge,
      ),
    );
  }
}

/// The group count, for the phone and a desktop page too short for tiles.
class ProxyGroupsSummaryCard extends ConsumerWidget {
  const ProxyGroupsSummaryCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    final known = _knownGroups(ref);
    final groups = known ?? const <Group>[];
    final density = DashboardDensityScope.of(context);
    final metrics = _figureMetricsOf(density);
    final figure = switch (known) {
      null => _GroupsFigureSkeleton(metrics: metrics),
      [] => _GroupsEmptySummary(metrics: metrics),
      _ => _GroupsFigure(groups: known, metrics: metrics),
    };
    if (density.isDesktop) {
      return DashboardCard(
        semanticLabel: appLocalizations.proxyGroup,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _GroupsHeader(groups: groups),
            const Spacer(),
            figure,
            const Spacer(),
          ],
        ),
      );
    }
    return DashboardCard(
      semanticLabel: appLocalizations.proxyGroup,
      onTap: groups.isEmpty ? null : () => showProxiesSheet(context),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _GroupsHeader(groups: groups),
          const SizedBox(height: 12),
          figure,
        ],
      ),
    );
  }
}

/// As tall as the figure it stands in for.
class _GroupsEmptySummary extends ConsumerWidget {
  const _GroupsEmptySummary({required this.metrics});

  final _FigureMetrics metrics;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (:title, :reason, :failed) = _emptyTextsOf(context, ref);
    final texts = Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTextStyle.headline.of(context, emphasized: true),
        ),
        if (reason != null)
          Text(
            reason,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: DashboardText.label(context),
          ),
      ],
    );
    return SizedBox(
      height: metrics.style.leading * DashboardDensityScope.scaleOf(context),
      child: failed
          ? texts
          : DashboardCappedRow(
              start: texts,
              end: Center(
                child: _Stacked(
                  size: metrics.icon,
                  children: List.filled(
                    _stackedIcons,
                    _BlankIcon(size: metrics.icon),
                  ),
                ),
              ),
            ),
    );
  }
}
