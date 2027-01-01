import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart';

import 'live_status.dart';
import 'live_status_list_hero.dart';

final class _UnloadedRuleSetsStatus extends LiveStatusWarnings {
  const _UnloadedRuleSetsStatus(this.names);

  final List<String> names;

  @override
  int get length => names.length;

  @override
  String labelOf(BuildContext context) =>
      context.appLocalizations.unloadedRuleSets;

  @override
  LiveStatusCard cardOf(
    BuildContext context,
    WidgetRef ref,
    LiveStatusCardScope scope,
  ) {
    final colorScheme = context.colorScheme;
    final appLocalizations = context.appLocalizations;
    final isLoading = ref.watch(loadingProvider(LoadingTag.unloadedRuleSets));
    final action = ref.read(proxiesActionProvider.notifier);
    return (
      hero: LiveStatusListHero(
        count: names.length,
        rowOf: (index) => (text: names[index], detail: ''),
        glyph: AppGlyphs.warning,
        glyphColor: colorScheme.warning,
        scope: scope,
      ),
      title: appLocalizations.unloadedRuleSets,
      body: appLocalizations.unloadedRuleSetsDesc(names.fewNamed),
      action: (
        label: isLoading ? appLocalizations.loading : appLocalizations.retry,
        onPressed: () {
          if (!isLoading) unawaited(action.retryRuleSets(names));
        },
        background: colorScheme.warningFill,
        foreground: colorScheme.onWarningFill,
      ),
      ask: null,
    );
  }
}

List<LiveStatus> watchUnloadedRuleSetStatuses(WidgetRef ref) {
  final names = ref.watch(unloadedRuleSetsProvider);
  return [if (names.isNotEmpty) _UnloadedRuleSetsStatus(names)];
}
