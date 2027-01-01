import 'package:collection/collection.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/form/form.dart';
import 'package:fl_clash/host/generated/host_api.dart' show ProviderKind;
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class RuleTypeRow extends StatelessWidget {
  const RuleTypeRow({
    super.key,
    required this.title,
    required this.type,
    required this.typesOf,
    required this.onPicked,
  });

  final String title;
  final RuleAction type;
  final List<RuleAction> Function() typesOf;
  final ValueChanged<RuleAction> onPicked;

  @override
  Widget build(BuildContext context) => PickerFormRow(
    title: title,
    value: type.value,
    onPressed: () async {
      final picked = await showNestedSheet<RuleAction>(
        context,
        builder: (context) => SelectionSheet<RuleAction>(
          title: title,
          sections: [
            SelectionSection(
              items: typesOf(),
              subtitleBuilder: (context, type) => type.getDesc(context),
            ),
          ],
          labelBuilder: (type) => type.value,
          selectedOf: (_) => type,
          onSelected: (type) => Navigator.of(context).pop(type),
        ),
      );
      if (picked != null && context.mounted) onPicked(picked);
    },
  );
}

class RuleSetRow extends ConsumerWidget {
  const RuleSetRow({
    super.key,
    required this.profileId,
    required this.name,
    this.missing = false,
    required this.onPicked,
  });

  final int profileId;
  final String? name;

  /// Whether one was asked for and none is picked.
  final bool missing;
  final ValueChanged<String> onPicked;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.appLocalizations;
    final name = this.name;
    final invalid =
        name != null &&
        !ref.watch(customProfileRuleProviderIsValidProvider(profileId, name));
    return PickerFormRow(
      title: l.ruleSet,
      value: name ?? l.selectRuleSet,
      invalid: invalid || missing,
      message: invalid ? l.invalidRuleSet(name) : null,
      onPressed: () async {
        final picked = await showNestedSheet<String>(
          context,
          builder: (context) => Consumer(
            builder: (context, ref, _) => SelectionSheet<String>(
              title: l.ruleSet,
              sections: [
                SelectionSection(
                  items: ref
                      .watch(appProviderNamesProvider(ProviderKind.rule))
                      .toList(),
                ),
              ],
              labelBuilder: (name) => name,
              selectedOf: (_) => name,
              onSelected: (name) => Navigator.of(context).pop(name),
              emptyLabel: l.nullTip(l.ruleProviders),
            ),
          ),
        );
        if (picked != null && context.mounted) onPicked(picked);
      },
    );
  }
}

/// [basics] that no group is named after, the groups of a custom profile and
/// the local proxies it takes.
List<SelectionSection<String>> outboundSections(
  BuildContext context,
  WidgetRef ref,
  int? profileId, {
  required List<String> basics,
  required String groupLabel,
  String? Function(String name)? noteOf,
}) {
  final l = context.appLocalizations;
  final data = profileId == null
      ? null
      : ref.watch(customProfileDataProvider(profileId));
  final groups = {
    for (final group in data?.proxyGroups ?? const <ProxyGroup>[])
      group.name: group.type.name,
  };
  final proxies = {
    if (profileId != null)
      for (final proxy
          in ref.watch(customNamedProxiesProvider(profileId)) ??
              const <CustomProxy>[])
        proxy.name: proxy.type,
  };
  SelectionSection<String> section(String label, Map<String, String> types) =>
      SelectionSection(
        label: label,
        items: types.keys.toList(),
        subtitleBuilder: (_, name) => noteOf?.call(name) ?? types[name],
      );
  return [
    SelectionSection(
      label: l.basicStrategy,
      items: basics.whereNot(groups.containsKey).toList(),
    ),
    section(groupLabel, groups),
    section(l.localProxies, proxies),
  ];
}
