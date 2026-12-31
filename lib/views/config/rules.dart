import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/features/features.dart';
import 'package:fl_clash/models/clash_config.dart';
import 'package:fl_clash/models/config.dart' show tailscaleOutbound;
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class AddedRulesView extends ConsumerWidget {
  const AddedRulesView({super.key});

  Future<void> _handleAddOrUpdate(
    BuildContext context,
    WidgetRef ref, [
    Rule? rule,
  ]) async {
    final notifier = ref.read(globalRulesProvider.notifier);
    final exits = customExitsOf(ref.read(globalRulesProvider).value ?? []);
    final res = await showFormSheet<Rule>(
      context: context,
      builder: (_) => RuleForm(rule: rule, exits: exits),
    );
    if (res != null && context.mounted) {
      notifier.put(res);
    }
  }

  void _handleQuickActions(BuildContext context, WidgetRef ref) {
    showNestedSheet<void>(
      context,
      builder: (_) =>
          RulePresetSheet(onAdd: ref.read(globalRulesProvider.notifier).putAll),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    final meshOutbounds = ref.watch(meshOutboundsProvider);
    return ListEditorPage<Rule, int>(
      title: appLocalizations.addedRules,
      idOf: (rule) => rule.id,
      itemsOf: (ref) => ref.watch(globalRulesProvider).value,
      itemBuilder: (_, _, rule, _, isEditing, isSelected, onToggleSelected) =>
          RuleItem(
            isEditing: isEditing,
            isSelected: isSelected,
            rule: rule,
            // Each profile has its own groups, so no other target is known here.
            invalidMessageOf: (rule) =>
                rule.ruleTarget == tailscaleOutbound &&
                    !meshOutbounds.contains(tailscaleOutbound)
                ? appLocalizations.invalidPolicy(tailscaleOutbound)
                : null,
            onSelected: onToggleSelected,
            onEdit: (rule) => _handleAddOrUpdate(context, ref, rule),
          ),
      onReorder: ref.read(globalRulesProvider.notifier).order,
      onAdd: () => _handleAddOrUpdate(context, ref),
      addMenuItems: [
        PopupMenuItem(
          glyph: AppGlyphs.rulePresets,
          label: appLocalizations.quickActions,
          onPressed: () => _handleQuickActions(context, ref),
        ),
      ],
      onDelete: ref.read(globalRulesProvider.notifier).delAll,
      searchFieldsOf: (rule) => rule.searchFields,
      emptyLabel: appLocalizations.nullTip(appLocalizations.rule),
      prototypeItem: ruleRowPrototype,
    );
  }
}
