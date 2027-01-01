import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/ui/list_item.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod/misc.dart' show ProviderListenable;

export 'package:riverpod/misc.dart' show ProviderListenable;

typedef ConfigLabel = String Function(AppLocalizations appLocalizations);

typedef ConfigWriter<T> = void Function(WidgetRef ref, T value);

typedef ConfigValidator =
    String? Function(String? value, AppLocalizations appLocalizations);

String? validateCidr(String? value, AppLocalizations appLocalizations) {
  return isCidr(value ?? '') ? null : appLocalizations.invalidCidrContent;
}

/// The sniffer's address lists also take mihomo's geoip: and rule-set: items.
String? validateIpMatcher(String? value, AppLocalizations appLocalizations) {
  final lower = value?.toLowerCase() ?? '';
  if (lower.startsWith('geoip:') || lower.startsWith('rule-set:')) {
    return null;
  }
  return validateCidr(value, appLocalizations);
}

final _portRange = RegExp(r'^([0-9]{1,5})(?:-([0-9]{1,5}))?$');

String? validateHost(String? value, AppLocalizations appLocalizations) {
  return isHost(value ?? '') ? null : appLocalizations.invalidHostContent;
}

String? validateListenAddress(
  String? value,
  AppLocalizations appLocalizations,
) {
  return isListenAddress(value ?? '')
      ? null
      : appLocalizations.invalidListenContent;
}

String? validatePortRange(String? value, AppLocalizations appLocalizations) {
  final match = _portRange.firstMatch(value ?? '');
  if (match == null ||
      [?match[1], ?match[2]].any((port) => int.parse(port) > 65535)) {
    return appLocalizations.invalidPortRangeContent;
  }
  return null;
}

abstract class _ConfigItem<T> extends ConsumerWidget {
  const _ConfigItem({
    super.key,
    required this.selector,
    required this.title,
    required this.onChanged,
    this.leading,
    this.minVerticalPadding,
  });

  final ProviderListenable<T> selector;
  final ConfigLabel title;
  final ConfigWriter<T> onChanged;
  final Widget? leading;
  final double? minVerticalPadding;

  Widget buildItem(
    BuildContext context,
    WidgetRef ref,
    AppLocalizations appLocalizations,
    T value,
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    return buildItem(context, ref, appLocalizations, ref.watch(selector));
  }
}

class ConfigToggleItem extends _ConfigItem<bool> {
  const ConfigToggleItem({
    super.key,
    required super.selector,
    required super.title,
    required super.onChanged,
    super.leading,
    super.minVerticalPadding,
    this.enabled = true,
  });

  final bool enabled;

  @override
  Widget buildItem(
    BuildContext context,
    WidgetRef ref,
    AppLocalizations appLocalizations,
    bool value,
  ) {
    return ListItem.toggle(
      leading: leading,
      minVerticalPadding: minVerticalPadding,
      title: Text(title(appLocalizations)),
      value: value,
      onChanged: enabled ? (value) => onChanged(ref, value) : null,
    );
  }
}

class ConfigOptionsItem<T> extends _ConfigItem<T> {
  const ConfigOptionsItem({
    super.key,
    required super.selector,
    required super.title,
    required super.onChanged,
    required this.options,
    required this.textBuilder,
    this.available,
    super.leading,
    super.minVerticalPadding,
  });

  final List<T> options;
  final String Function(T value) textBuilder;

  /// Hides the options it rejects, except the one in use.
  final ProviderListenable<bool Function(T option)>? available;

  @override
  Widget buildItem(
    BuildContext context,
    WidgetRef ref,
    AppLocalizations appLocalizations,
    T value,
  ) {
    final available = this.available;
    final isAvailable = available == null ? null : ref.watch(available);
    return ListItem<T>.options(
      leading: leading,
      minVerticalPadding: minVerticalPadding,
      title: Text(title(appLocalizations)),
      options: isAvailable == null
          ? options
          : [
              for (final option in options)
                if (option == value || isAvailable(option)) option,
            ],
      value: value,
      textBuilder: textBuilder,
      onChanged: (value) => onChanged(ref, value),
    );
  }
}

class ConfigTextItem extends _ConfigItem<String> {
  const ConfigTextItem({
    super.key,
    required super.selector,
    required super.title,
    required super.onChanged,
    this.maxLength,
    this.keyboardType,
    this.validator,
    this.normalize,
    this.allowEmpty = false,
    super.leading,
  });

  final int? maxLength;
  final TextInputType? keyboardType;
  final ConfigValidator? validator;
  final String Function(String value)? normalize;
  final bool allowEmpty;

  String? _normalize(String? value) {
    if (value == null) {
      return null;
    }
    return normalize?.call(value) ?? value;
  }

  @override
  Widget buildItem(
    BuildContext context,
    WidgetRef ref,
    AppLocalizations appLocalizations,
    String value,
  ) {
    final label = title(appLocalizations);
    final validator = this.validator;
    return ListItem.input(
      leading: leading,
      title: Text(label),
      subtitle: value.isEmpty ? null : Text(value),
      dialogTitle: label,
      value: value,
      maxLength: maxLength,
      keyboardType: keyboardType,
      validator: (text) {
        final normalized = _normalize(text);
        if (normalized == null || normalized.isEmpty) {
          return allowEmpty ? null : appLocalizations.emptyTip(label);
        }
        return validator?.call(normalized, appLocalizations);
      },
      onChanged: (text) {
        final normalized = _normalize(text);
        if (normalized == null || normalized == value) {
          return;
        }
        onChanged(ref, normalized);
      },
    );
  }
}
