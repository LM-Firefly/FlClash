import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/host/run.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart';

import 'live_status.dart';
import 'live_status_list_hero.dart';

final class WarningsStatus extends LiveStatusWarnings {
  const WarningsStatus(this.groups);

  final List<List<Warning>> groups;

  @override
  bool get expands => true;

  @override
  int get length => groups.length;

  @override
  String labelOf(BuildContext context) =>
      context.appLocalizations.configWarnings;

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
        count: groups.length,
        rowOf: (index) => _rowOf(appLocalizations, groups[index]),
        listLinesOf: (index) => _namesOf(groups[index]),
        glyph: AppGlyphs.warning,
        glyphColor: colorScheme.warning,
        scope: scope,
      ),
      title: appLocalizations.configWarnings,
      body: appLocalizations.configWarningsCount(groups.length),
      action: listToggleOf(context, scope),
      ask: null,
    );
  }
}

LiveStatusListRow _rowOf(AppLocalizations l10n, List<Warning> group) {
  final first = group.first;
  if (group.length == 1) return (text: first.message, detail: first.path);
  final nodes = group.every((item) => item.subject?.kind == 'node');
  return (
    text: first.statement,
    detail: nodes
        ? l10n.configWarningNodes(group.length)
        : l10n.configWarningPlaces(group.length),
  );
}

List<String> _namesOf(List<Warning> group) => group.length == 1
    ? const []
    : [for (final item in group) item.subject?.name ?? item.path];

List<LiveStatus> watchConfigWarningStatuses(WidgetRef ref) {
  final groups = ref.watch(liveConfigWarningGroupsProvider);
  return [if (groups.isNotEmpty) WarningsStatus(groups)];
}
