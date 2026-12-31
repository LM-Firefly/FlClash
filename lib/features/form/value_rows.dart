import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart';

import 'form_row.dart';

class SwitchFormRow extends StatelessWidget {
  const SwitchFormRow({
    super.key,
    required this.title,
    required this.value,
    required this.onChanged,
    this.leading,
  });

  final String title;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final onChanged = this.onChanged;
    return FormRow(
      title: title,
      leading: leading,
      onPressed: onChanged == null ? null : () => onChanged(!value),
      trailing: Switch(value: value, onChanged: onChanged),
    );
  }
}

class NumberFormRow extends StatelessWidget {
  const NumberFormRow({
    super.key,
    required this.title,
    required this.value,
    required this.onChanged,
    this.leading,
    this.suffix,
  });

  final String title;
  final int? value;
  final ValueChanged<int?> onChanged;
  final Widget? leading;
  final String? suffix;

  @override
  Widget build(BuildContext context) {
    final field = FormRowTextField(
      keyboardType: TextInputType.number,
      inputFormatters: TextInputLimits.digitsOnly(TextInputLimits.number),
      initialValue: value?.toString(),
      onChanged: (value) => onChanged(int.tryParse(value)),
      hintText: context.appLocalizations.optional,
    );
    final suffix = this.suffix;
    return FormRow(
      title: title,
      leading: leading,
      trailing: suffix == null
          ? field
          : Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 4,
              children: [
                Flexible(child: field),
                Text(suffix, style: AppTextStyle.subheadline.of(context)),
              ],
            ),
    );
  }
}

/// A row whose value is picked on a page of its own.
class PickerFormRow extends StatelessWidget {
  const PickerFormRow({
    super.key,
    required this.title,
    required this.value,
    required this.onPressed,
    this.leading,
    this.invalid = false,
    this.message,
  });

  final String title;
  final String value;
  final VoidCallback onPressed;
  final Widget? leading;
  final bool invalid;

  /// What is wrong with an [invalid] value, behind a button before it.
  final String? message;

  @override
  Widget build(BuildContext context) {
    final color = invalid
        ? context.colorScheme.error
        : context.colorScheme.onSurfaceVariant;
    final message = this.message;
    return FormRow(
      title: title,
      leading: leading,
      invalid: invalid,
      onPressed: onPressed,
      trailing: Row(
        spacing: 4,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (message != null) InfoMessageButton(message: message),
          Flexible(
            child: TooltipText(
              text: Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.listValueStyle.copyWith(color: color),
              ),
            ),
          ),
          GlyphIcon(AppGlyphs.chevronForward, color: invalid ? color : null),
        ],
      ),
    );
  }
}
