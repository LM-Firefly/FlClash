import 'package:fl_clash/enum/enum.dart';

import 'clash_config.dart';

final _nestedRuleSet = RegExp(
  r'(\(\s*RULE-SET\s*,\s*)((?:[^,()]|\([^,()]*\))+?)(\s*[,)])',
  caseSensitive: false,
);

extension RuleReferences on Rule {
  /// mihomo's ProviderNames: an undeclared one rejects the whole config.
  List<String> get ruleSets => switch (ruleAction) {
    RuleAction.RULE_SET => [?ruleProvider],
    _ when ruleAction.nestsRules => [
      for (final match in _nestedRuleSet.allMatches(content ?? '')) match[2]!,
    ],
    _ => const [],
  };

  Rule renamedRuleSets(Map<String, String> names) {
    final content = this.content;
    return switch (ruleAction) {
      RuleAction.RULE_SET => copyWith(
        ruleProvider: names[ruleProvider] ?? ruleProvider,
      ),
      _ when ruleAction.nestsRules && content != null => copyWith(
        content: content.replaceAllMapped(
          _nestedRuleSet,
          (match) => '${match[1]}${names[match[2]] ?? match[2]}${match[3]}',
        ),
      ),
      _ => this,
    };
  }
}
