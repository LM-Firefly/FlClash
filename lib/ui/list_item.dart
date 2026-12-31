import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import 'keep_open.dart';

sealed class _ListItemAction {
  const _ListItemAction();
}

final class _DefaultAction extends _ListItemAction {
  const _DefaultAction();
}

final class _ToggleAction extends _ListItemAction {
  final bool value;
  final ValueChanged<bool>? onChanged;

  const _ToggleAction({required this.value, this.onChanged});
}

final class _CheckboxAction extends _ListItemAction {
  final bool value;
  final ValueChanged<bool?>? onChanged;

  const _CheckboxAction({required this.value, this.onChanged});
}

final class _OpenAction extends _ListItemAction {
  final Widget? widget;
  final WidgetBuilder? builder;
  final ValueChanged<dynamic>? onChanged;

  final bool forceFull;

  const _OpenAction({
    this.widget,
    this.builder,
    this.onChanged,
    required this.forceFull,
  }) : assert((widget == null) != (builder == null));

  Widget buildPage(BuildContext context) => widget ?? builder!(context);
}

final class _OptionsAction<T> extends _ListItemAction {
  final List<T> options;
  final T value;
  final String Function(T value) textBuilder;
  final ValueChanged<T> onChanged;
  final Set<T> sectionStarts;
  final List<PopupMenuItem> actions;
  final bool enabled;

  const _OptionsAction({
    required this.options,
    required this.textBuilder,
    required this.value,
    required this.onChanged,
    required this.sectionStarts,
    required this.actions,
    required this.enabled,
  });
}

final class _InputAction extends _ListItemAction {
  final String title;
  final String? description;
  final String value;
  final String? suffixText;
  final String? hintText;
  final ValueChanged<String?> onChanged;
  final FormFieldValidator<String>? validator;
  final int? maxLength;
  final TextInputType? keyboardType;
  final String? resetValue;

  const _InputAction({
    required this.title,
    this.description,
    required this.value,
    this.suffixText,
    this.hintText,
    required this.onChanged,
    this.resetValue,
    this.validator,
    this.maxLength,
    this.keyboardType,
  });
}

class ListItem<T> extends StatelessWidget {
  final Widget? leading;
  final Widget title;
  final Widget? subtitle;
  final EdgeInsetsGeometry? padding;
  final Widget? trailing;
  final _ListItemAction _action;
  final double? minVerticalPadding;
  final void Function()? onTap;

  const ListItem({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.padding,
    this.trailing,
    this.onTap,
    this.minVerticalPadding,
  }) : _action = const _DefaultAction();

  ListItem.open({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    Widget? widget,
    WidgetBuilder? builder,
    ValueChanged<dynamic>? onChanged,
    bool forceFull = true,
    this.minVerticalPadding,
  }) : assert((widget == null) != (builder == null)),
       _action = _OpenAction(
         widget: widget,
         builder: builder,
         onChanged: onChanged,
         forceFull: forceFull,
       ),
       padding = null,
       onTap = null;

  ListItem.options({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    required List<T> options,
    required T value,
    required String Function(T value) textBuilder,
    required ValueChanged<T> onChanged,
    Set<T> sectionStarts = const {},
    List<PopupMenuItem> actions = const [],
    bool enabled = true,
    this.minVerticalPadding,
  }) : _action = _OptionsAction<T>(
         options: options,
         value: value,
         textBuilder: textBuilder,
         onChanged: onChanged,
         sectionStarts: sectionStarts,
         actions: actions,
         enabled: enabled,
       ),
       trailing = null,
       padding = null,
       onTap = null;

  ListItem.input({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    required String dialogTitle,
    String? dialogDescription,
    required String value,
    String? suffixText,
    String? hintText,
    required ValueChanged<String?> onChanged,
    FormFieldValidator<String>? validator,
    int? maxLength,
    TextInputType? keyboardType,
    String? resetValue,
    this.minVerticalPadding,
  }) : _action = _InputAction(
         title: dialogTitle,
         description: dialogDescription,
         value: value,
         suffixText: suffixText,
         hintText: hintText,
         onChanged: onChanged,
         validator: validator,
         maxLength: maxLength,
         keyboardType: keyboardType,
         resetValue: resetValue,
       ),
       padding = null,
       onTap = null;

  ListItem.checkbox({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    bool value = false,
    ValueChanged<bool?>? onChanged,
    this.minVerticalPadding,
  }) : _action = _CheckboxAction(value: value, onChanged: onChanged),
       trailing = null,
       padding = null,
       onTap = null;

  ListItem.toggle({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    required bool value,
    ValueChanged<bool>? onChanged,
    this.minVerticalPadding,
  }) : _action = _ToggleAction(value: value, onChanged: onChanged),
       trailing = null,
       padding = null,
       onTap = null;

  Widget _buildRow(
    BuildContext context, {
    required ItemPosition? position,
    void Function()? onTap,
    Widget? trailing,
    double trailingInset = 0,
  }) {
    trailing ??= this.trailing;
    final insets = context.listInsets;
    final padding =
        this.padding ??
        EdgeInsetsDirectional.only(
          start: insets.leading,
          end: trailing == null
              ? insets.leading
              : insets.trailing - trailingInset - trailingInsetOf(trailing),
        );
    if (position != null) {
      // OpenContainer reparents the closed tile out of the section's provider.
      return ItemPositionProvider(
        position: position,
        child: DecorationListItem(
          leading: leading,
          useItemIcon: true,
          title: title,
          subtitle: subtitle,
          trailing: trailing,
          contentPadding: padding,
          minVerticalPadding: minVerticalPadding,
          onPressed: onTap,
        ),
      );
    }
    final row = ListRow(
      leading: leading,
      useItemIcon: true,
      title: title,
      subtitle: subtitle,
      trailing: trailing,
      padding: padding,
      minVerticalPadding: minVerticalPadding,
    );
    if (onTap == null) {
      return row;
    }
    return PressSurface(
      fill: Colors.transparent,
      shape: AppShape.all(AppCorner.none),
      onPressed: onTap,
      child: row,
    );
  }

  Future<void> _editInput(BuildContext context, _InputAction input) async {
    final value = await showFloatingDialog<String>(
      context: Navigator.of(context, rootNavigator: true).context,
      child: KeptOpen(
        child: InputDialog(
          title: input.title,
          description: input.description,
          value: input.value,
          suffixText: input.suffixText,
          hintText: input.hintText,
          resetValue: input.resetValue,
          inputFormatters: input.maxLength == null
              ? null
              : [LengthLimitingTextInputFormatter(input.maxLength)],
          keyboardType: input.keyboardType,
          validator: input.validator,
        ),
      ),
    );
    input.onChanged(value);
  }

  Widget get _pageTrailing =>
      trailing ?? const GlyphIcon(Glyphs.chevronForward);

  /// The most a value at a row's end takes from the title and subtitle.
  static const valueMaxWidth = 160.0;

  // The glyph's stroke ends 6.7 inside its box; iOS's ends 0.7 inside its own.
  /// What the chevron glyph leaves beside its stroke.
  static const chevronInset = 6.0;

  /// A row's padding when it ends in a chevron, whose stroke then meets the
  /// margin the row's other ends keep.
  static EdgeInsetsDirectional chevronPaddingOf(BuildContext context) {
    final insets = context.listInsets;
    return EdgeInsetsDirectional.only(
      start: insets.leading,
      end: insets.trailing - chevronInset,
    );
  }

  RoundedSuperellipseBorder? _closedShapeOf(
    BuildContext context,
    ItemPosition? position,
  ) {
    if (position == null) {
      return null;
    }
    final segmented = SegmentedListScope.of(context);
    return AppShape.of(listItemRadiusOf(position, segmented: segmented));
  }

  @override
  Widget build(BuildContext context) {
    final position = ItemPositionProvider.of(context)?.position;
    switch (_action) {
      case final _OpenAction openDelegate:
        final onChanged = openDelegate.onChanged;
        if (!context.isMobileView) {
          return _buildRow(
            context,
            position: position,
            trailing: _pageTrailing,
            trailingInset: chevronInset,
            onTap: () async {
              final result = await showNestedExtend<dynamic>(
                context,
                forceFull: openDelegate.forceFull,
                builder: openDelegate.buildPage,
              );
              onChanged?.call(result);
            },
          );
        }
        return OpenContainer<dynamic>(
          clipBehavior: Clip.none,
          closedShape: _closedShapeOf(context, position),
          closedBuilder: (context, action) {
            return _buildRow(
              context,
              position: position,
              trailing: _pageTrailing,
              trailingInset: chevronInset,
              onTap: action,
            );
          },
          onClosed: onChanged,
          openBuilder: (context, action) {
            return openDelegate.buildPage(context);
          },
        );
      case final _OptionsAction options:
        final optionsDelegate = options as _OptionsAction<T>;
        PopupOpen? openMenu;
        return _buildRow(
          context,
          position: position,
          // As on an iOS pop-up row, a tap anywhere opens the value's menu.
          onTap: optionsDelegate.enabled ? () => openMenu?.call() : null,
          trailingInset: _OptionsValueButton.endInset,
          trailing: PopupAnchor(
            bare: true,
            targetBuilder: (open) {
              openMenu = open;
              return _OptionsValueButton(
                label: optionsDelegate.textBuilder(optionsDelegate.value),
                onPressed: optionsDelegate.enabled ? open : null,
              );
            },
            popupBuilder: (_) => PopupMenu(
              items: [
                for (final option in optionsDelegate.options)
                  PopupMenuItem(
                    label: optionsDelegate.textBuilder(option),
                    checked: option == optionsDelegate.value,
                    section: optionsDelegate.sectionStarts.contains(option)
                        ? const PopupMenuSection()
                        : null,
                    onPressed: () => optionsDelegate.onChanged(option),
                  ),
                ...optionsDelegate.actions,
              ],
            ),
          ),
        );
      case final _InputAction inputDelegate:
        return _buildRow(
          context,
          position: position,
          onTap: () => _editInput(context, inputDelegate),
        );
      case final _CheckboxAction checkboxDelegate:
        return _buildRow(
          context,
          position: position,
          onTap: checkboxDelegate.onChanged == null
              ? null
              : () {
                  checkboxDelegate.onChanged!(!checkboxDelegate.value);
                },
          trailing: Checkbox(
            value: checkboxDelegate.value,
            onChanged: checkboxDelegate.onChanged,
          ),
        );
      case final _ToggleAction toggleAction:
        return _buildRow(
          context,
          position: position,
          onTap: toggleAction.onChanged == null
              ? null
              : () {
                  toggleAction.onChanged!(!toggleAction.value);
                },
          trailing: Switch(
            value: toggleAction.value,
            onChanged: toggleAction.onChanged,
          ),
        );
      case _DefaultAction():
        return _buildRow(context, position: position, onTap: onTap);
    }
  }
}

class _OptionsValueButton extends StatelessWidget {
  const _OptionsValueButton({required this.label, required this.onPressed});

  static const _padding = 8.0;

  static const endInset = _padding + 5.7;

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: onPressed,
      style: ButtonStyle.from(
        foregroundColor: context.colorScheme.onSurfaceVariant,
        textStyle: context.listTitleStyle,
        padding: const EdgeInsets.symmetric(horizontal: _padding),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 4,
        children: [
          Flexible(
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: ListItem.valueMaxWidth,
              ),
              child: PopupValueText(
                label,
                alignment: AlignmentDirectional.centerEnd,
              ),
            ),
          ),
          const GlyphIcon(Glyphs.picker),
        ],
      ),
    );
  }
}
