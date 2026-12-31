import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/host/run.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart';

import 'live_status.dart';
import 'live_status_list_hero.dart';

final class _SkippedRulesStatus extends LiveStatusWarnings {
  const _SkippedRulesStatus(this.rules);

  final List<SkippedRule> rules;

  @override
  bool get expands => true;

  @override
  int get length => rules.length;

  @override
  String labelOf(BuildContext context) => context.appLocalizations.skippedRules;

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
        count: rules.length,
        rowOf: (index) {
          final SkippedRule(:rule, :lacking, :name) = rules[index];
          return (
            text: rule,
            detail: switch (lacking) {
              Lacking.ruleSet => appLocalizations.lacksRuleSet(name),
              Lacking.subRule => appLocalizations.lacksSubRule(name),
            },
          );
        },
        glyph: AppGlyphs.warning,
        glyphColor: colorScheme.warning,
        scope: scope,
      ),
      title: appLocalizations.skippedRules,
      body: appLocalizations.skippedRulesDesc,
      action: listToggleOf(context, scope),
      ask: null,
    );
  }
}

List<LiveStatus> watchSkippedRuleStatuses(WidgetRef ref) {
  final rules = ref.watch(skippedRulesProvider);
  return [if (rules.isNotEmpty) _SkippedRulesStatus(rules)];
}
