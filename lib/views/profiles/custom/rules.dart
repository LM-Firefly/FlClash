import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/form/form.dart';
import 'package:fl_clash/models/clash_config.dart';
import 'package:fl_clash/models/config.dart' show tailscaleOutbound;
import 'package:fl_clash/models/custom_profile_issues.dart';
import 'package:fl_clash/pages/editor.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/profiles/custom/pickers.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class CustomRulesView extends ConsumerStatefulWidget {
  final int profileId;

  const CustomRulesView(this.profileId, {super.key});

  @override
  ConsumerState createState() => _CustomRulesViewState();
}

class _CustomRulesViewState extends ConsumerState<CustomRulesView> {
  int get _profileId => widget.profileId;

  void _handleReorder(int oldIndex, int newIndex) {
    ref
        .read(profileRulesProvider(_profileId).notifier)
        .order(oldIndex, newIndex);
  }

  void _handleQuickActions() {
    showNestedSheet<void>(
      context,
      builder: (_) => RulePresetSheet(
        onAdd: ref.read(profileRulesProvider(_profileId).notifier).putAll,
      ),
    );
  }

  void _handleDelete(Set<int> ruleIds) {
    ref.read(profileRulesProvider(_profileId).notifier).delAll(ruleIds);
  }

  Future<void> _handleConfirmDelete(Rule rule) async {
    final appLocalizations = context.appLocalizations;
    final confirmed = await dialogs.confirmDelete(
      appLocalizations.deleteTip(appLocalizations.rule),
    );
    if (confirmed && mounted) {
      _handleDelete({rule.id});
    }
  }

  void _handleDuplicate(Set<int> ruleIds) {
    final notifier = ref.read(profileRulesProvider(_profileId).notifier);
    notifier.insertAfterEach({
      for (final rule in notifier.value)
        if (ruleIds.contains(rule.id)) rule.id: rule.copyWith(id: snowflake.id),
    });
  }

  List<PopupMenuItem> _menuItems(Rule rule) {
    final appLocalizations = context.appLocalizations;
    return [
      PopupMenuItem(
        glyph: AppGlyphs.copy,
        label: appLocalizations.copy,
        onPressed: () => _handleDuplicate({rule.id}),
      ),
      PopupMenuItem(
        glyph: AppGlyphs.delete,
        label: appLocalizations.delete,
        danger: true,
        onPressed: () => _handleConfirmDelete(rule),
      ),
    ];
  }

  Future<void> _handleQuickEdit() {
    final appLocalizations = context.appLocalizations;
    final provider = profileRulesProvider(_profileId);
    final previous = ref.read(provider).value;
    if (previous == null) {
      return Future.value();
    }
    final notifier = ref.read(provider.notifier);
    return showQuickEdit(
      context,
      title: appLocalizations.rule,
      content: encodeRuleList(previous),
      schema: EditorSchema.rules,
      invalidMessage: appLocalizations.ruleListInvalid,
      apply: (content) async {
        final rules = <Rule>[];
        try {
          final decoded = await decodeRuleList(content, previous: previous);
          if (!mounted) {
            throw const QuickEditCancelled();
          }
          for (final (:line, :rule) in decoded) {
            if (rule.ruleAction == RuleAction.SUB_RULE) {
              continue;
            }
            final error = _ruleSaveError(context, rule);
            if (error != null) {
              throw MessageException(
                appLocalizations.lineIssueTip(line, error),
              );
            }
            rules.add(rule);
          }
        } on RuleLineException catch (error) {
          throw MessageException(
            appLocalizations.lineIssueTip(error.line, switch (error.option) {
              final option? => appLocalizations.ruleOptionUnsupported(option),
              null => appLocalizations.ruleTextInvalid,
            }),
          );
        }
        notifier.setAll(rules);
      },
    );
  }

  void _handleAddOrUpdate({Rule? rule}) {
    showNestedFormSheet<Rule>(
      context: context,
      profileId: widget.profileId,
      overrides: [
        ruleProvider.overrideWithBuild((_, _) => rule ?? Rule.init()),
      ],
      currentOf: (ref) => ref.read(ruleProvider),
      formBuilder: (_) => const _AddOrEditRuleView(),
    );
  }

  @override
  Widget build(context) {
    final appLocalizations = context.appLocalizations;
    final profileData = ref.watch(customProfileDataProvider(_profileId));
    return ListEditorPage<Rule, int>(
      title: appLocalizations.rule,
      idOf: (rule) => rule.id,
      itemsOf: (ref) {
        return ref.watch(profileRulesProvider(_profileId)).value;
      },
      itemBuilder:
          (context, ref, rule, index, isEditing, isSelected, onToggleSelected) {
            return RuleItem(
              invalidMessageOf: (target) {
                final issues = profileData == null
                    ? const <CustomIssue>[]
                    : customRuleIssues(target, profileData);
                return issues.isEmpty ? null : issues.getMessage(context);
              },
              isEditing: isEditing,
              isSelected: isSelected,
              rule: rule,
              onSelected: onToggleSelected,
              onEdit: (rule) {
                _handleAddOrUpdate(rule: rule);
              },
            );
          },
      onQuickEdit: _handleQuickEdit,
      onReorder: _handleReorder,
      onAdd: () => _handleAddOrUpdate(),
      addMenuItems: [
        PopupMenuItem(
          glyph: AppGlyphs.rulePresets,
          label: appLocalizations.quickActions,
          onPressed: _handleQuickActions,
        ),
      ],
      onDelete: _handleDelete,
      menuItemsOf: _menuItems,
      searchFieldsOf: (rule) => rule.searchFields,
      emptyLabel: appLocalizations.ruleEmpty,
      prototypeItem: ruleRowPrototype,
    );
  }
}

class _AddOrEditRuleView extends ConsumerStatefulWidget {
  const _AddOrEditRuleView();

  @override
  ConsumerState<_AddOrEditRuleView> createState() => _AddOrEditRuleViewState();
}

class _AddOrEditRuleViewState extends ConsumerState<_AddOrEditRuleView> {
  @override
  void initState() {
    super.initState();
    NestedFormSheet.bindSave(context, _handleSave);
  }

  Widget _buildTypeItem(RuleAction action) {
    return RuleTypeRow(
      title: context.appLocalizations.proxyType,
      type: action,
      typesOf: () => [
        for (final action in RuleAction.values)
          if (action != RuleAction.SUB_RULE &&
              action.matchedOn(ref.read(hostFeaturesProvider)))
            action,
      ],
      onPicked: (action) =>
          _update((state) => state.copyWith(ruleAction: action)),
    );
  }

  Widget _buildContentItem(String? content) {
    final appLocalizations = context.appLocalizations;
    final payloadError = ref.watch(
      ruleProvider.select((state) => state.payloadError),
    );
    final field = FormRowTextField(
      initialValue: content,
      keyboardType: TextInputType.name,
      autocorrect: false,
      inputFormatters: TextInputLimits.limit(TextInputLimits.rule),
      onChanged: (value) {
        ref
            .read(ruleProvider.notifier)
            .update((state) => state.copyWith(content: value));
      },
      hintText: appLocalizations.inputRuleContent,
    );
    return FormRow(
      invalid: payloadError != null,
      title: appLocalizations.content,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (payloadError != null)
            InfoMessageButton(message: payloadError.getMessage(context)),
          Flexible(child: field),
        ],
      ),
    );
  }

  Widget _buildRuleProviderItem(int profileId, String? ruleProvider) {
    return RuleSetRow(
      profileId: profileId,
      name: ruleProvider,
      onPicked: (name) =>
          _update((state) => state.copyWith(ruleProvider: name)),
    );
  }

  Future<void> _handleSelectedTarget() async {
    final res = await Navigator.of(context).push(
      PagedSheetRoute(
        builder: (context) => Consumer(
          builder: (_, ref, _) {
            final target = ref.watch(
              ruleProvider.select((state) => state.ruleTarget),
            );
            return SelectionSheet<String>(
              title: context.appLocalizations.splitStrategy,
              foldsSections: true,
              sections: outboundSections(
                context,
                ref,
                ProfileIdProvider.of(context)!.profileId,
                basics: [
                  ...RuleTarget.ruleTargetNames,
                  ...ref.watch(
                    offeredMeshOutboundsProvider(
                      picked: target == tailscaleOutbound,
                    ),
                  ),
                ],
                groupLabel: context.appLocalizations.ruleTarget,
              ),
              labelBuilder: (item) => item,
              selectedOf: (_) => target,
              onSelected: (item) => Navigator.of(context).pop(item),
            );
          },
        ),
      ),
    );
    if (res == null) {
      return;
    }
    ref
        .read(ruleProvider.notifier)
        .update((state) => state.copyWith(ruleTarget: res));
  }

  Widget _buildTargetItem(int profileId, String? target) {
    final appLocalizations = context.appLocalizations;
    return Consumer(
      builder: (_, ref, _) {
        final invalid = !ref.watch(
          customProfileTargetIsValidProvider(profileId, target),
        );
        return PickerFormRow(
          title: appLocalizations.splitStrategy,
          value: target ?? appLocalizations.selectSplitStrategy,
          invalid: invalid,
          message: invalid && target != null
              ? appLocalizations.invalidPolicy(target)
              : null,
          onPressed: _handleSelectedTarget,
        );
      },
    );
  }

  void _update(Rule Function(Rule state) update) {
    ref.read(ruleProvider.notifier).update(update);
  }

  Future<void> _handleSave() async {
    final error = _handleSaveRule(context, ref);
    if (error != null) {
      await showSaveBlocked(context, error);
      return;
    }
    context.safeNestedPop();
  }

  Future<void> _handleDelete(int profileId) async {
    final appLocalizations = context.appLocalizations;
    final confirmed = await dialogs.confirmDelete(
      appLocalizations.deleteTip(appLocalizations.rule),
    );
    if (confirmed && mounted) {
      final id = ref.read(ruleProvider).id;
      ref.read(profileRulesProvider(profileId).notifier).delAll([id]);
      context.safeNestedPop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final profileId = ProfileIdProvider.of(context)!.profileId;
    final rule = ref.watch(ruleProvider);
    return Scaffold(
      confirmationAction: customSaveAction(context, onPressed: _handleSave),
      body: SectionsView(
        shrinkWrap: true,
        bottom: 20,
        children: [
          generateSection(
            title: appLocalizations.basicInfo,
            items: [
              _buildTypeItem(rule.ruleAction),
              if (rule.ruleAction != RuleAction.MATCH)
                rule.ruleAction == RuleAction.RULE_SET
                    ? _buildRuleProviderItem(profileId, rule.ruleProvider)
                    : _buildContentItem(rule.content),
              _buildTargetItem(profileId, rule.ruleTarget),
            ],
          ),
          if (rule.ruleAction.hasParams)
            RuleParamsSection(
              noResolve: rule.noResolve,
              src: rule.src,
              onNoResolve: (value) =>
                  _update((state) => state.copyWith(noResolve: value)),
              onSrc: (value) => _update((state) => state.copyWith(src: value)),
            ),
          generateSection(
            title: appLocalizations.action,
            items: [
              if (rule.id != -1)
                FormRow(
                  title: appLocalizations.delete,
                  titleStyle: TextStyle(color: context.colorScheme.error),
                  onPressed: () {
                    _handleDelete(profileId);
                  },
                ),
            ],
          ),
        ],
      ),
      title: rule.id == -1
          ? appLocalizations.addRule
          : appLocalizations.editRule,
    );
  }
}

String? _handleSaveRule(BuildContext context, WidgetRef ref) {
  final rule = ref.read(ruleProvider);
  final error = _ruleSaveError(context, rule);
  if (error != null) {
    return error;
  }
  final profileId = ProfileIdProvider.of(context)!.profileId;
  Rule addedRule = rule;
  if (rule.id == -1) {
    addedRule = rule.copyWith(id: snowflake.id);
  }
  ref.read(profileRulesProvider(profileId).notifier).put(addedRule);
  return null;
}

String? _ruleSaveError(BuildContext context, Rule rule) {
  final appLocalizations = context.appLocalizations;
  if (rule.ruleAction == RuleAction.SUB_RULE) {
    return appLocalizations.invalidSubRule(rule.subRule ?? '');
  }
  final payloadError = rule.payloadError;
  if (payloadError != null) {
    return payloadError.getMessage(context);
  }
  if (rule.ruleAction != RuleAction.MATCH &&
      rule.realContent?.isNotEmpty != true) {
    return rule.ruleAction == RuleAction.RULE_SET
        ? appLocalizations.emptyTip(appLocalizations.ruleSet)
        : appLocalizations.contentNotEmpty;
  }
  if (rule.realTarget?.isNotEmpty != true) {
    return appLocalizations.splitStrategyNotEmpty;
  }
  return null;
}
