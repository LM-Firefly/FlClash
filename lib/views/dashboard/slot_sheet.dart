import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'edit.dart';
import 'grid.dart';
import 'layout.dart';
import 'style.dart';
import 'widget_registry.dart';
import 'widgets/card.dart';
import 'widgets/widgets.dart';

const _sheetInset = 16.0;
const _pairColumnMin = 240.0;

typedef _Candidate = ({String label, Widget card, VoidCallback onChosen});

/// Offers the cards no cell of the four column grid shows, drawn as the grid
/// would draw them, to take the place of the card in [slot].
Future<void> showDashboardSlotSheet(
  BuildContext context, {
  required int slot,
}) => showDashboardEditorSheet(context, DashboardSlotSheet(slot: slot));

/// The same for the switches of the control row.
Future<void> showDashboardSwitchSheet(
  BuildContext context, {
  required int slot,
}) => showDashboardEditorSheet(context, DashboardSwitchSheet(slot: slot));

class DashboardSlotSheet extends ConsumerWidget {
  const DashboardSlotSheet({super.key, required this.slot});

  final int slot;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final slots = ref.watch(
      appSettingProvider.select((state) => state.dashboardSlots),
    );
    final gap = cardSpacingOf(context, ref.watch(viewModeProvider));
    return _ReplaceSheet(
      replaced: slots[slot].label(context),
      height: DashboardRowHeights.of(context).middle,
      gap: gap,
      candidates: [
        for (final card in dashboardSlotWidgets)
          if (!slots.contains(card))
            (
              label: card.label(context),
              card: card.gridCard(gap: gap),
              onChosen: () => ref
                  .read(appSettingProvider.notifier)
                  .update(
                    (state) => state.copyWith(
                      dashboardSlots: [...state.dashboardSlots]..[slot] = card,
                    ),
                  ),
            ),
      ],
    );
  }
}

class DashboardSwitchSheet extends ConsumerWidget {
  const DashboardSwitchSheet({super.key, required this.slot});

  final int slot;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final switches = ref.watch(
      appSettingProvider.select((state) => state.dashboardSwitches),
    );
    final others = [
      for (final kind in DashboardSwitchKind.cells)
        if (!switches.contains(kind)) kind,
    ];
    return _ReplaceSheet(
      replaced: switches[slot].label(context),
      height: DashboardRowHeights.of(context).control,
      gap: cardSpacingOf(context, ref.watch(viewModeProvider)),
      candidates: [
        for (final kind in others)
          (
            label: kind.label(context),
            card: DashboardSwitchTile(kind, siblings: others),
            onChosen: () => ref
                .read(appSettingProvider.notifier)
                .update(
                  (state) => state.copyWith(
                    dashboardSwitches: [...state.dashboardSwitches]
                      ..[slot] = kind,
                  ),
                ),
          ),
      ],
    );
  }
}

class _ReplaceSheet extends StatelessWidget {
  const _ReplaceSheet({
    required this.replaced,
    required this.height,
    required this.gap,
    required this.candidates,
  });

  final String replaced;
  final double height;
  final double gap;
  final List<_Candidate> candidates;

  @override
  Widget build(BuildContext context) {
    final shape = AppShape.all(
      dashboardCardRadius(DashboardDensityScope.of(context)),
    );
    return Scaffold(
      backgroundColor: DashboardColors.of(context).page,
      title: context.appLocalizations.dashboardReplaceCard(replaced),
      body: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          _sheetInset,
          context.contentTopPadding,
          _sheetInset,
          _sheetInset + context.bottomInset,
        ),
        child: WidthBuilder(
          builder: (context, width) {
            final columns = width >= _pairColumnMin * 2 + gap ? 2 : 1;
            final cell = (width - gap * (columns - 1)) / columns;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final (:label, :card, :onChosen) in candidates)
                  SizedBox(
                    width: cell,
                    height: height,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        ExcludeSemantics(
                          child: ExcludeFocus(
                            child: RepaintBoundary(child: card),
                          ),
                        ),
                        PressSurface(
                          fill: Colors.transparent,
                          shape: shape,
                          onPressed: () {
                            onChosen();
                            Navigator.of(context).pop();
                          },
                          childFills: true,
                          child: Semantics(
                            label: label,
                            child: const SizedBox.expand(),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}
