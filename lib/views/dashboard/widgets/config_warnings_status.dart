import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart';

import 'live_status.dart';
import 'live_status_list_hero.dart';

final class WarningsStatus extends LiveStatus {
  const WarningsStatus(this.items, {super.preview});

  final List<ConfigWarning> items;

  @override
  bool get expands => true;

  @override
  String? pillNumber(int count) => count > 1 ? '$count' : '${items.length}';

  @override
  LiveStatusPill pillOf(BuildContext context) {
    final colorScheme = context.colorScheme;
    return (
      fill: colorScheme.warningFill,
      content: colorScheme.onWarningFill,
      label: context.appLocalizations.configWarnings,
      glyph: const GlyphIcon(AppGlyphs.warning, fill: 1),
    );
  }

  @override
  LiveStatusCard cardOf(
    BuildContext context,
    WidgetRef ref,
    LiveStatusCardScope scope,
  ) {
    final colorScheme = context.colorScheme;
    final appLocalizations = context.appLocalizations;
    return (
      tint: colorScheme.warningContainer,
      hero: LiveStatusListHero(
        count: items.length,
        rowOf: (index) =>
            (text: items[index].message, detail: items[index].path),
        glyph: AppGlyphs.warning,
        glyphColor: colorScheme.warning,
        scope: scope,
      ),
      title: appLocalizations.configWarnings,
      body: appLocalizations.configWarningsCount(items.length),
      action: (
        label: scope.listOpen
            ? appLocalizations.showLess
            : appLocalizations.viewAll,
        onPressed: scope.effect(scope.toggleList),
        background: scope.neutral,
        foreground: colorScheme.onSurface,
      ),
      ask: null,
    );
  }
}

List<LiveStatus> watchConfigWarningStatuses(
  WidgetRef ref, {
  required bool separateCore,
}) {
  final warnings = ref.watch(liveConfigWarningsProvider);
  return [if (warnings.isNotEmpty) WarningsStatus(warnings)];
}

const configWarningStatusPreviews = <LiveStatus>[
  WarningsStatus([
    ConfigWarning(
      level: ConfigWarningLevel.warning,
      path: 'proxies[12]',
      message: "relay-1: proxy type 'easytier' is not supported by this core",
    ),
    ConfigWarning(
      level: ConfigWarningLevel.warning,
      path: 'proxy-groups.Streaming',
      message:
          'every member is unsupported, connections through this group are refused',
    ),
    ConfigWarning(
      level: ConfigWarningLevel.warning,
      path: 'rules[48]',
      message: 'rule script [pick] not found, so the rule never matches',
    ),
    ConfigWarning(
      level: ConfigWarningLevel.warning,
      path: 'tun.exclude-uid-range',
      message:
          'key is not supported by this core and is ignored, so the TUN captures other traffic than the profile says',
    ),
    ConfigWarning(
      level: ConfigWarningLevel.warning,
      path: 'dns.nameserver[0]',
      message:
          'dns.nameserver[0] is ignored: easytier DNS is not supported by this core',
    ),
  ], preview: 'warnings'),
];
