import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';

import 'form_row.dart';
import 'selection_sheet.dart';

/// The settings of a form that have a row only once added: a row for each of
/// [options] that is [shown], then one that offers the rest.
class OptionalRows<O extends Object> extends StatelessWidget {
  const OptionalRows({
    super.key,
    required this.options,
    required this.shown,
    required this.labelOf,
    required this.sectionOf,
    this.sections = const [],
    required this.rowBuilder,
    required this.onAdded,
    required this.onRemoved,
  });

  final List<O> options;
  final Set<O> shown;
  final String Function(O option) labelOf;
  final String Function(O option) sectionOf;

  /// The sections offered first, the others following as [options] has them.
  final List<String> sections;

  final Widget Function(O option, Widget leading) rowBuilder;

  /// Called from the sheet that offers the options, which can outlive the form.
  final ValueChanged<O> onAdded;
  final ValueChanged<O> onRemoved;

  void _handleAdd(BuildContext context, List<O> remaining) {
    final title = context.appLocalizations.addSettingEntry;
    final bySection = {for (final section in sections) section: <O>[]};
    for (final option in remaining) {
      bySection.putIfAbsent(sectionOf(option), () => []).add(option);
    }
    Navigator.of(context).push(
      PagedSheetRoute(
        builder: (_) => SelectionSheet<O>(
          title: title,
          sections: [
            for (final MapEntry(:key, :value) in bySection.entries)
              if (value.isNotEmpty) SelectionSection(label: key, items: value),
          ],
          labelBuilder: labelOf,
          selectedOf: (_) => null,
          removeOnSelect: true,
          onSelected: onAdded,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final remaining = [
      for (final option in options)
        if (!shown.contains(option)) option,
    ];
    void handleAdd() => _handleAdd(context, remaining);
    return generateAnimatedSection(
      title: appLocalizations.options,
      items: [
        for (final option in options)
          if (shown.contains(option))
            KeyedSubtree(
              key: ValueKey(option),
              child: rowBuilder(
                option,
                EntryButton.remove(onPressed: () => onRemoved(option)),
              ),
            ),
        if (remaining.isNotEmpty)
          AddEntryRow(
            title: appLocalizations.addSettingEntry,
            onPressed: handleAdd,
          ),
      ],
    );
  }
}
