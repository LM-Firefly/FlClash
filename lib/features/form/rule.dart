library;

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/clash_config.dart';
import 'package:fl_clash/models/config.dart' show tailscaleOutbound;
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'form_page.dart';
import 'form_row.dart';
import 'value_rows.dart';

/// Rule lists run to thousands of rows, so a rule row is padded tighter than
/// other list rows.
const ruleRowVerticalPadding = 7.0;

/// The row a list of rules measures its rows by: they run to thousands, and an
/// estimate misses the end by the catch-all rules, which stand a line shorter.
const ruleRowPrototype = ItemPositionProvider(
  position: ItemPosition.middle,
  child: RuleItem(
    rule: Rule(content: 'example.com', ruleTarget: 'DIRECT'),
  ),
);

class RuleItem extends StatelessWidget {
  static const _targetMaxWidthFactor = 0.5;
  static const _targetMinWidthFactor = 0.3;
  static const _labelTargetGap = 16.0;

  final bool isSelected;
  final bool isEditing;
  final Rule rule;

  /// Without it the row has no selection checkbox.
  final void Function()? onSelected;
  final void Function(Rule rule)? onEdit;
  final String? Function(Rule rule)? invalidMessageOf;

  final ({bool value, ValueChanged<bool> onChanged})? toggle;

  const RuleItem({
    super.key,
    this.isSelected = false,
    required this.rule,
    this.onSelected,
    this.onEdit,
    this.invalidMessageOf,
    this.isEditing = false,
    this.toggle,
  });

  ({bool invalid, Color? color, String? message}) _checkInvalid(
    BuildContext context,
  ) {
    final message = invalidMessageOf?.call(rule);
    if (rule.customExit) {
      return (
        invalid: false,
        color: context.colorScheme.tertiary,
        message: null,
      );
    }
    if (message == null && rule.ruleAction != RuleAction.SUB_RULE) {
      final ruleTarget = (rule.ruleTarget ?? '').toUpperCase();
      final color = switch (ruleTarget) {
        'DIRECT' || 'COMPATIBLE' => context.colorScheme.success,
        _ when RuleTarget.rejects(ruleTarget) => context.colorScheme.warning,
        _ => null,
      };
      if (color != null) {
        return (invalid: false, color: color, message: null);
      }
    }
    final invalid = message != null;
    return (
      invalid: invalid,
      color: invalid ? context.colorScheme.error : context.colorScheme.tertiary,
      message: message,
    );
  }

  Widget _buildInfoWidget(BuildContext context, String message) {
    return MinIconButtonTheme(
      child: IconButton(
        tooltip: context.appLocalizations.tip,
        onPressed: () {
          dialogs.showAlert(message: TextSpan(text: message));
        },
        icon: GlyphIcon(
          AppGlyphs.info,
          fill: 1,
          size: 16.ap(context),
          color: context.colorScheme.error,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final checkResult = _checkInvalid(context);
    final invalid = checkResult.invalid;
    final title = Center(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final labelStyle = DefaultTextStyle.of(context).style.toJetBrainsMono;
          final actionWidth = globalState.measure
              .computeTextSize(Text(rule.ruleAction.value, style: labelStyle))
              .width;
          final maxWidth = constraints.maxWidth;
          final targetMaxWidth = (maxWidth - _labelTargetGap - actionWidth)
              .clamp(
                maxWidth * _targetMinWidthFactor,
                maxWidth * _targetMaxWidthFactor,
              );
          return Row(
            mainAxisSize: MainAxisSize.max,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: _RuleItemLabel(rule: rule, style: labelStyle),
              ),
              const SizedBox(width: _labelTargetGap),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: targetMaxWidth),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (checkResult.message case final message?)
                      _buildInfoWidget(context, message),
                    if (rule.realTarget != null)
                      Flexible(
                        child: TooltipText(
                          text: Text(
                            rule.realTarget!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyle.subheadline
                                .of(context)
                                .toJetBrainsMono
                                .copyWith(color: checkResult.color),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
    final onSelected = this.onSelected;
    final onEdit = this.onEdit;
    if (toggle case (:final value, :final onChanged)) {
      return DecorationListItem(
        minVerticalPadding: ruleRowVerticalPadding,
        horizontalTitleGap: 12,
        invalid: invalid,
        title: title,
        trailing: Switch(value: value, onChanged: onChanged),
        onPressed: () => onChanged(!value),
      );
    }
    if (onSelected == null) {
      return DecorationListItem(
        minVerticalPadding: ruleRowVerticalPadding,
        horizontalTitleGap: 0,
        invalid: invalid,
        title: title,
        onPressed: onEdit == null ? null : () => onEdit(rule),
      );
    }
    return SelectedDecorationListItem(
      minVerticalPadding: ruleRowVerticalPadding,
      isSelected: isSelected,
      isEditing: isEditing,
      horizontalTitleGap: 0,
      invalid: invalid,
      onSelected: () {
        onSelected();
      },
      title: title,
      onPressed: () {
        onEdit?.call(rule);
      },
    );
  }
}

class _RuleItemLabel extends StatelessWidget {
  const _RuleItemLabel({required this.rule, required this.style});

  final Rule rule;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final content = rule.realContent ?? '';
    return Column(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          rule.ruleAction.value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: style,
        ),
        if (content.isNotEmpty)
          Flexible(
            child: TooltipText(
              text: Text(
                content,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.listSubtitleStyle.toJetBrainsMono.copyWith(
                  color: style.color?.opacity60,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

enum _RuleField { content, target, exit }

typedef OutboundPick = ({String name, bool exit});

const OutboundPick _newExit = (name: '', exit: true);

class RuleForm extends ConsumerStatefulWidget {
  final Rule? rule;

  /// The custom exits other added rules already go to.
  final Iterable<String> exits;

  /// Picks the target from what the profile has, in place of [exits]; no new
  /// exit can be named then.
  final Future<OutboundPick?> Function(
    BuildContext context,
    OutboundPick current,
  )?
  pickTarget;

  const RuleForm({
    super.key,
    this.rule,
    this.exits = const [],
    this.pickTarget,
  });

  @override
  ConsumerState<RuleForm> createState() => _RuleFormState();
}

class _RuleFormState extends ConsumerState<RuleForm> {
  late RuleAction _ruleAction;
  late OutboundPick _target;
  late final TextEditingController _contentController;
  final _exitController = TextEditingController();
  late bool _noResolve;
  late bool _src;
  bool _attempted = false;

  @override
  void initState() {
    super.initState();
    final rule = widget.rule;
    _ruleAction = rule?.ruleAction ?? RuleAction.addedRuleActions.first;
    _target = (
      name: rule?.ruleTarget ?? RuleTarget.ruleTargetNames.first,
      exit: rule?.customExit ?? false,
    );
    _contentController = TextEditingController(text: rule?.content);
    _noResolve = rule?.noResolve ?? false;
    _src = rule?.src ?? false;
  }

  @override
  void dispose() {
    _contentController.dispose();
    _exitController.dispose();
    super.dispose();
  }

  ({_RuleField field, String message})? _issue() {
    final appLocalizations = context.appLocalizations;
    final content = _contentController.text;
    if (content.isEmpty) {
      return (
        field: _RuleField.content,
        message: appLocalizations.emptyTip(appLocalizations.content),
      );
    }
    final payloadError = Rule(
      ruleAction: _ruleAction,
      content: content,
    ).payloadError;
    if (payloadError != null) {
      return (
        field: _RuleField.content,
        message: payloadError.getMessage(context),
      );
    }
    if (_target == _newExit) {
      final name = _exitController.text.trim();
      if (name.isEmpty) {
        return (
          field: _RuleField.exit,
          message: appLocalizations.emptyTip(appLocalizations.name),
        );
      }
      if (RuleTarget.ruleTargets.contains(name)) {
        return (
          field: _RuleField.exit,
          message: appLocalizations.existsTip(appLocalizations.name),
        );
      }
    } else if (_target.name.isEmpty) {
      return (
        field: _RuleField.target,
        message: appLocalizations.splitStrategyNotEmpty,
      );
    }
    return null;
  }

  void _handleSubmit() {
    if (_issue() != null) {
      setState(() {
        _attempted = true;
      });
      return;
    }
    final target = _target == _newExit
        ? (name: _exitController.text.trim(), exit: true)
        : _target;
    Navigator.of(context).pop(
      (widget.rule ?? Rule(id: snowflake.id)).copyWith(
        ruleAction: _ruleAction,
        content: _contentController.text,
        ruleTarget: target.name,
        customExit: target.exit,
        noResolve: _noResolve,
        src: _src,
      ),
    );
  }

  String _targetLabel(OutboundPick target) =>
      target == _newExit ? context.appLocalizations.customExit : target.name;

  void _handleTarget(OutboundPick target) {
    setState(() {
      _target = target;
    });
  }

  Future<void> _handlePickTarget(
    Future<OutboundPick?> Function(BuildContext, OutboundPick) pick,
  ) async {
    final target = await pick(context, _target);
    if (target != null && mounted) {
      _handleTarget(target);
    }
  }

  Widget _buildTargetRow() {
    final appLocalizations = context.appLocalizations;
    if (widget.pickTarget case final pick?) {
      return PickerFormRow(
        title: appLocalizations.splitStrategy,
        value: _target.name,
        onPressed: () => _handlePickTarget(pick),
      );
    }
    final basic = [
      for (final name in {
        ...RuleTarget.ruleTargetNames,
        ...ref.watch(offeredMeshOutboundsProvider()),
        if (!_target.exit && _target.name == tailscaleOutbound) _target.name,
      })
        (name: name, exit: false),
    ];
    final exits = [
      for (final name in {
        ...widget.exits,
        if (_target.exit && _target != _newExit) _target.name,
      })
        (name: name, exit: true),
    ];
    final targets = [...basic, ...exits, _newExit];
    return ListItem<OutboundPick>.options(
      title: Text(appLocalizations.splitStrategy),
      options: [if (!targets.contains(_target)) _target, ...targets],
      value: _target,
      textBuilder: _targetLabel,
      sectionStarts: {?exits.firstOrNull, _newExit},
      onChanged: _handleTarget,
    );
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final issue = _attempted ? _issue() : null;
    return FormPage(
      title: widget.rule != null
          ? appLocalizations.editRule
          : appLocalizations.addRule,
      onSave: _handleSubmit,
      error: issue?.message,
      children: [
        generateSection(
          title: appLocalizations.basicInfo,
          items: [
            ListItem<RuleAction>.options(
              title: Text(appLocalizations.proxyType),
              options: [
                for (final action in RuleAction.addedRuleActions)
                  if (action == _ruleAction ||
                      action.matchedOn(ref.watch(hostFeaturesProvider)))
                    action,
              ],
              value: _ruleAction,
              textBuilder: (action) => action.value,
              onChanged: (action) {
                setState(() {
                  _ruleAction = action;
                });
              },
            ),
            FormRow(
              title: appLocalizations.content,
              invalid: issue?.field == _RuleField.content,
              trailing: FormRowTextField(
                controller: _contentController,
                hintText: appLocalizations.inputRuleContent,
                autocorrect: false,
                inputFormatters: TextInputLimits.limit(TextInputLimits.rule),
                onChanged: (_) {
                  if (_attempted) {
                    setState(() {});
                  }
                },
                onFieldSubmitted: (_) => _handleSubmit(),
              ),
            ),
            _buildTargetRow(),
            if (_target == _newExit)
              FormRow(
                title: appLocalizations.name,
                invalid: issue?.field == _RuleField.exit,
                trailing: FormRowTextField(
                  controller: _exitController,
                  hintText: appLocalizations.inputExitName,
                  autofocus: true,
                  autocorrect: false,
                  inputFormatters: [
                    FilteringTextInputFormatter.singleLineFormatter,
                    FilteringTextInputFormatter.deny(','),
                    ...TextInputLimits.limit(TextInputLimits.name),
                  ],
                  onChanged: (_) {
                    if (_attempted) {
                      setState(() {});
                    }
                  },
                  onFieldSubmitted: (_) => _handleSubmit(),
                ),
              ),
          ],
        ),
        if (_ruleAction.hasParams)
          RuleParamsSection(
            noResolve: _noResolve,
            src: _src,
            onNoResolve: (value) {
              setState(() {
                _noResolve = value;
              });
            },
            onSrc: (value) {
              setState(() {
                _src = value;
              });
            },
          ),
      ],
    );
  }
}

class RuleParamsSection extends StatelessWidget {
  const RuleParamsSection({
    super.key,
    required this.noResolve,
    required this.src,
    required this.onNoResolve,
    required this.onSrc,
  });

  final bool noResolve;
  final bool src;
  final ValueChanged<bool> onNoResolve;
  final ValueChanged<bool> onSrc;

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    return generateSection(
      title: appLocalizations.additionalParameters,
      items: [
        // The core turns no-resolve on with src.
        SwitchFormRow(
          title: appLocalizations.noResolveHostname,
          value: noResolve || src,
          onChanged: src ? null : onNoResolve,
        ),
        SwitchFormRow(
          title: appLocalizations.matchSourceIp,
          value: src,
          onChanged: onSrc,
        ),
      ],
    );
  }
}
