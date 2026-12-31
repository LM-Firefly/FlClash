import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/host/run.dart';
import 'package:fl_clash/host/run_labels.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart';

import 'live_status.dart';
import 'live_status_list_hero.dart';

final class ServiceFaultsStatus extends LiveStatusList {
  const ServiceFaultsStatus(this.faults);

  final List<ServiceFault> faults;

  @override
  bool get expands => true;

  @override
  int get length => faults.length;

  @override
  LiveStatusPill pillOf(BuildContext context) {
    final colorScheme = context.colorScheme;
    return (
      fill: colorScheme.errorFill,
      content: colorScheme.onErrorFill,
      label: context.appLocalizations.serviceFaults,
      glyph: const GlyphIcon(AppGlyphs.error, fill: 1),
    );
  }

  @override
  LiveStatusLanding landingOf(BuildContext context, Color neutral) =>
      LiveStatusLanding(
        context.colorScheme.errorContainer,
        main: context.colorScheme.error,
        cut: SurfaceLevel.floatingOf(
          context.colorScheme,
        ).colorOf(context.colorScheme),
        parts: [LiveStatusListHero.firstMark(faults.length)],
        near: true,
      );

  @override
  LiveStatusCard cardOf(
    BuildContext context,
    WidgetRef ref,
    LiveStatusCardScope scope,
  ) {
    final colorScheme = context.colorScheme;
    final appLocalizations = context.appLocalizations;
    return (
      hero: LiveStatusListHero(
        count: faults.length,
        rowOf: (index) => (
          text: faults[index].serviceLabel,
          detail: faults[index].reasonLabel,
        ),
        glyph: AppGlyphs.error,
        glyphColor: colorScheme.error,
        scope: scope,
      ),
      title: appLocalizations.serviceFaults,
      body: faults.length == 1
          ? '${faults.single.serviceLabel}\n${faults.single.reasonLabel}'
          : appLocalizations.serviceFaultsCount(faults.length),
      action: listToggleOf(context, scope),
      ask: null,
    );
  }
}

List<LiveStatus> watchServiceFaultStatuses(WidgetRef ref) {
  final faults = ref.watch(serviceFaultsProvider);
  return [if (faults.isNotEmpty) ServiceFaultsStatus(faults)];
}
