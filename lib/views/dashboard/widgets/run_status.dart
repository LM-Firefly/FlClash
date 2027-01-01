import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/dashboard/layout.dart';
import 'package:fl_clash/views/dashboard/style.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'outbound_mode.dart';
import 'profile_detail.dart';
import 'status_metrics.dart';

// A cell's press surface reaches this far past its text, which stays in line
// with the header above it.
const _cellInset = EdgeInsets.symmetric(horizontal: 8, vertical: 4);
const _pickerSize = 14.0;

class RunTimeStatusContent extends StatelessWidget {
  const RunTimeStatusContent({super.key, required this.header});

  final Widget header;

  @override
  Widget build(BuildContext context) {
    final metrics = statusMetricsOf(DashboardDensityScope.of(context));
    return StatusColumn(
      inset: _cellInset,
      header: header,
      hero: StatusFigure(
        child: RepaintBoundary(child: _RunTime(style: metrics.figure)),
      ),
      footer: _Cells(gap: metrics.cellGap - _cellInset.horizontal),
    );
  }
}

class _RunTime extends LiveConsumerWidget {
  const _RunTime({required this.style});

  final AppTextStyle style;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final runTime = ref.watch(runTimeProvider);
    final isUntimed =
        runTime == null &&
        ref.watch(isStartShownProvider) &&
        !ref.watch(isStartingProvider);
    return Semantics(
      label: context.appLocalizations.runTime,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: AlignmentDirectional.centerStart,
        child: Text(
          isUntimed ? '—' : getTimeText(runTime),
          maxLines: 1,
          style: DashboardText.figure(
            context,
            style,
            color: runTime == null
                ? context.colorScheme.onSurfaceVariant
                : null,
          ),
        ),
      ),
    );
  }
}

class _Cells extends ConsumerWidget {
  const _Cells({required this.gap});

  final double gap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    final profile = ref.watch(
      currentProfileProvider.select((profile) => profile?.realLabel),
    );
    final switchable = ref.watch(
      profilesProvider.select((profiles) => profiles.length > 1),
    );
    final mode = ref.watch(
      patchClashConfigProvider.select((state) => state.mode),
    );
    return Row(
      spacing: gap,
      children: [
        Flexible(
          child: _Cell(
            label: appLocalizations.profile,
            value: profile ?? appLocalizations.addProfile,
            semanticLabel: appLocalizations.switchProfile,
            picks: switchable,
            onPressed: () => showProfilesSheet(context),
          ),
        ),
        // With no profile there are no rules or proxies, so every mode goes
        // direct.
        if (profile == null)
          _Cell(label: appLocalizations.outboundMode, value: '—')
        else
          PopupAnchor(
            placement: PopupPlacement.overAnchorStart,
            bare: true,
            targetBuilder: (open) => _Cell(
              label: appLocalizations.outboundMode,
              value: mode.label,
              picks: true,
              onPressed: open,
            ),
            popupBuilder: (_) => PopupMenu(
              items: [
                for (final item in Mode.values)
                  PopupMenuItem(
                    label: item.label,
                    glyph: outboundModeGlyphOf(item),
                    checked: item == mode,
                    onPressed: () => changeOutboundMode(ref, item),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _Cell extends StatelessWidget {
  const _Cell({
    required this.label,
    required this.value,
    this.semanticLabel,
    this.picks = false,
    this.onPressed,
  });

  final String label;
  final String value;
  final String? semanticLabel;

  /// Whether pressing it offers other values to pick from.
  final bool picks;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final secondary = context.colorScheme.onSurfaceVariant;
    return PressSurface(
      fill: Colors.transparent,
      shape: AppShape.all(AppCorner.sm),
      padding: _cellInset,
      onPressed: onPressed,
      child: Semantics(
        label: semanticLabel,
        child: StatusCell(
          label: label,
          value: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 2,
            children: [
              Flexible(
                child: EmojiText(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: StatusCell.valueStyle(context),
                ),
              ),
              if (picks)
                GlyphIcon(
                  AppGlyphs.picker,
                  size: _pickerSize,
                  color: secondary,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
