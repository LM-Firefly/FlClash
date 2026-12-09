import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'edit.dart';
import 'layout.dart';
import 'style.dart';
import 'widgets/card.dart';
import 'widgets/status_card.dart';

const _sheetInset = 16.0;
const _badgeInset = 12.0;

/// The status card is never removed, so it wears its settings where another
/// card wears its remove badge.
class StatusSettingsBadge extends StatelessWidget {
  const StatusSettingsBadge({super.key});

  @override
  Widget build(BuildContext context) {
    return DashboardEditBadge(
      glyph: AppGlyphs.settings,
      tooltip: context.appLocalizations.statusCardSettings,
      onPressed: () => showStatusSettingsSheet(context),
    );
  }
}

Future<void> showStatusSettingsSheet(BuildContext context) {
  final density = DashboardDensityScope.of(context);
  final scale = DashboardDensityScope.scaleOf(context);
  return showSheet<void>(
    context: context,
    props: SheetProps(backgroundColor: DashboardColors.of(context).page),
    builder: (_) => DashboardDensityScope(
      density: density,
      scale: scale,
      child: const StatusSettingsSheet(),
    ),
  );
}

class StatusSettingsSheet extends ConsumerWidget {
  const StatusSettingsSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    final selected = ref.watch(
      appSettingProvider.select((state) => state.statusCardStyle),
    );
    final density = DashboardDensityScope.of(context);
    final height = density.isDesktop
        ? DashboardRowHeights.of(context).top
        : null;
    final shape = AppShape.all(dashboardCardRadius(density));
    return Scaffold(
      backgroundColor: DashboardColors.of(context).page,
      title: appLocalizations.statusCardSettings,
      body: SingleChildScrollView(
        padding: context.listInsets.page().copyWith(
          top: context.contentTopPadding,
          bottom: _sheetInset + context.bottomInset,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            generateSection(
              atTop: true,
              footer: appLocalizations.statusExitAddressDesc,
              items: [
                ConfigToggleItem(
                  selector: appSettingProvider.select(
                    (state) => state.statusCardExitAddress,
                  ),
                  title: (l10n) => l10n.statusExitAddress,
                  onChanged: (ref, value) => ref
                      .read(appSettingProvider.notifier)
                      .update(
                        (state) => state.copyWith(statusCardExitAddress: value),
                      ),
                ),
              ],
            ),
            ListHeader(title: appLocalizations.style),
            Column(
              spacing: _sheetInset,
              children: [
                for (final style in StatusCardStyle.values)
                  SizedBox(
                    height: height,
                    child: Stack(
                      children: [
                        ExcludeSemantics(
                          child: AbsorbPointer(
                            child: RepaintBoundary(
                              child: StatusCard(style: style, preview: true),
                            ),
                          ),
                        ),
                        Positioned.fill(
                          child: PressSurface(
                            fill: Colors.transparent,
                            shape: shape,
                            onPressed: () => ref
                                .read(appSettingProvider.notifier)
                                .update(
                                  (state) =>
                                      state.copyWith(statusCardStyle: style),
                                ),
                            childFills: true,
                            child: Semantics(
                              selected: style == selected,
                              label: switch (style) {
                                StatusCardStyle.classic =>
                                  appLocalizations.statusStyleClassic,
                                StatusCardStyle.bloom =>
                                  appLocalizations.statusStyleBloom,
                              },
                              child: const SizedBox.expand(),
                            ),
                          ),
                        ),
                        if (style == selected)
                          const PositionedDirectional(
                            top: _badgeInset,
                            end: _badgeInset,
                            child: SelectionBadge(),
                          ),
                      ],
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
