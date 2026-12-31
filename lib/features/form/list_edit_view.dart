import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'list_editor_page.dart';
import 'quick_edit.dart';

/// Public for `MapEditView`, whose entries are entered in a form.
abstract class EditViewState<W extends ConsumerStatefulWidget, T>
    extends ConsumerState<W>
    with KeepsOpen<W> {
  List<T> _entries = [];
  late final List<T> _initialEntries;
  var _selected = <String>{};

  String get title;

  String? get description;

  List<T> get initialEntries;

  String idOf(T entry);

  Widget buildTitle(T entry);

  Widget? buildSubtitle(T entry);

  bool sameEntries(List<T> a, List<T> b);

  Object popResult(List<T> entries);

  @protected
  List<T> get entries => _entries;

  /// Adds when [entry] is null and edits it otherwise.
  Future<T?> showEntryEditor(T? entry);

  Future<void> showQuickEdit(List<T> entries, ValueChanged<List<T>> onChanged);

  @override
  void initState() {
    super.initState();
    _entries = List<T>.from(initialEntries);
    _initialEntries = List<T>.from(_entries);
  }

  void _handleReorder(int oldIndex, int newIndex) {
    _entries = _entries.copyAndReorder(oldIndex, newIndex);
    setState(() {});
  }

  void _handleSelected(T entry) {
    setState(() {
      _selected = {..._selected}..addOrRemove(idOf(entry));
    });
  }

  void _handleSelectAll() {
    final ids = _entries.map(idOf).toSet();
    setState(() {
      _selected = _selected.containsAll(ids) ? {} : ids;
    });
  }

  Future<void> _handleAdd() async {
    final added = await showEntryEditor(null);
    if (!mounted || added == null) return;
    _entries = [..._entries, added];
    setState(() {});
  }

  Future<void> _handleQuickEdit() {
    return showQuickEdit(_entries, (entries) {
      if (!mounted) return;
      _entries = entries;
      setState(() {});
    });
  }

  Future<void> _handleEdit(T entry) async {
    final next = await showEntryEditor(entry);
    if (!mounted || next == null) return;
    final id = idOf(entry);
    _entries = [
      for (final current in _entries)
        if (idOf(current) == id) next else current,
    ];
    setState(() {});
  }

  Future<void> _handleDelete() async {
    final confirmed = await dialogs.confirmDelete(
      context.appLocalizations.deleteMultipTip(title),
    );
    if (!confirmed || !mounted) {
      return;
    }
    setState(() {
      _entries = _entries
          .where((entry) => !_selected.contains(idOf(entry)))
          .toList();
      _selected = {};
    });
  }

  void _handleSave() {
    Navigator.of(context).pop(popResult(_entries));
  }

  Future<void> _handleBack() async {
    final res = await dialogs.showSaveChanges();
    if (res == null || !mounted) {
      return;
    }
    if (res) {
      _handleSave();
    } else {
      Navigator.of(context).pop();
    }
  }

  Future<void> _handleReset() async {
    final res = await dialogs.showMessage(
      message: TextSpan(text: context.appLocalizations.resetPageChangesTip),
      destructive: true,
      confirmText: context.appLocalizations.reset,
    );
    if (!mounted || res != true) {
      return;
    }
    _entries = _initialEntries;
    setState(() {});
  }

  Widget _buildEntry({
    required T entry,
    required int index,
    required int length,
    required bool isSelected,
    required bool isEditing,
  }) {
    final position = ItemPosition.get(index, length);
    return ReorderDragStartListener(
      key: ValueKey(idOf(entry)),
      index: index,
      child: ItemPositionProvider(
        position: position,
        child: SelectedDecorationListItem(
          title: buildTitle(entry),
          subtitle: buildSubtitle(entry),
          isSelected: isSelected,
          isEditing: isEditing,
          onSelected: () {
            _handleSelected(entry);
          },
          onPressed: () {
            _handleEdit(entry);
          },
        ),
      ),
    );
  }

  bool get _hasChanges => !sameEntries(_entries, _initialEntries);

  @override
  bool get keepsOpen => _hasChanges;

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final isEditing = _selected.isNotEmpty;
    final hasChanges = _hasChanges;
    return PopGuard(
      onPop: isEditing
          ? (_) {
              setState(() {
                _selected = {};
              });
              return false;
            }
          : hasChanges
          ? (_) {
              _handleBack();
              return false;
            }
          : null,
      child: Scaffold(
        title: title,
        confirmationAction: !isEditing && hasChanges
            ? IconButtonData(
                glyph: AppGlyphs.check,
                onPressed: _handleSave,
                tooltip: appLocalizations.save,
              )
            : null,
        selectionActions: [
          if (isEditing) ...[
            IconButtonData(
              glyph: AppGlyphs.delete,
              tooltip: appLocalizations.delete,
              onPressed: _handleDelete,
            ),
            IconButtonData(
              glyph: AppGlyphs.selectAll,
              tooltip: appLocalizations.selectAll,
              onPressed: _handleSelectAll,
            ),
          ],
        ],
        iconActions: [
          if (!isEditing && hasChanges)
            IconButtonData(
              glyph: AppGlyphs.reset,
              tooltip: appLocalizations.reset,
              onPressed: _handleReset,
            ),
        ],
        actions: [
          if (!isEditing)
            ListEditorAddAction(
              onAdd: _handleAdd,
              onQuickEdit: _handleQuickEdit,
            ),
        ],
        body: NullStatusSwitcher(
          isEmpty: _entries.isEmpty,
          nullStatus: NullStatus(
            label: appLocalizations.noData,
            description: description,
            illustration: NullStatusIllustration.data,
          ),
          child: PrismReorderableListView(
            padding: context.listInsets.page(
              top: context.contentTopPadding,
              bottom: 16 + context.bottomInset,
            ),
            itemCount: _entries.length,
            footer: description,
            itemBuilder: (context, index) {
              final entry = _entries[index];
              return _buildEntry(
                entry: entry,
                index: index,
                length: _entries.length,
                isSelected: _selected.contains(idOf(entry)),
                isEditing: isEditing,
              );
            },
            proxyDecorator: (child, index, animation) {
              final entry = _entries[index];
              return commonProxyDecorator(
                _buildEntry(
                  entry: entry,
                  index: index,
                  length: _entries.length,
                  isSelected: _selected.contains(idOf(entry)),
                  isEditing: isEditing,
                ),
                index,
                animation,
              );
            },
            onReorderItem: _handleReorder,
          ),
        ),
      ),
    );
  }
}

class ConfigListEditItem extends ConsumerWidget {
  const ConfigListEditItem({
    super.key,
    required this.selector,
    required this.title,
    required this.onChanged,
    this.itemMaxLength,
    this.itemValidator,
    this.itemSubtitle,
    this.itemEditor,
    this.description,
    this.subtitle,
    this.leading,
  });

  final ProviderListenable<List<String>> selector;
  final ConfigLabel title;
  final ConfigWriter<List<String>> onChanged;
  final int? itemMaxLength;
  final ConfigValidator? itemValidator;
  final String? Function(String item, AppLocalizations appLocalizations)?
  itemSubtitle;
  final ListItemEditor? itemEditor;
  final ConfigLabel? description;
  final ConfigLabel? subtitle;
  final Widget? leading;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    final value = ref.watch(selector);
    final subtitle = this.subtitle;
    final label = title(appLocalizations);
    final itemValidator = this.itemValidator;
    final itemSubtitle = this.itemSubtitle;
    return ListItem.open(
      leading: leading,
      title: Text(label),
      subtitle: Text(
        subtitle != null
            ? subtitle(appLocalizations)
            : value.isEmpty
            ? appLocalizations.none
            : appLocalizations.itemsCount(value.length),
      ),
      widget: ListEditView(
        title: label,
        description: description?.call(appLocalizations),
        items: value,
        itemMaxLength: itemMaxLength,
        itemValidator: itemValidator == null
            ? null
            : (item) => itemValidator(item, appLocalizations),
        titleBuilder: (item) => Text(item),
        subtitleBuilder: itemSubtitle == null
            ? null
            : (item) => switch (itemSubtitle(item, appLocalizations)) {
                final text? => Text(text),
                null => null,
              },
        itemEditor: itemEditor,
      ),
      onChanged: (items) {
        if (items is! List) {
          return;
        }
        final next = List<String>.from(items);
        if (!listEquals(next, value)) {
          onChanged(ref, next);
        }
      },
    );
  }
}

/// Adds to [items] when [item] is null and edits it otherwise.
typedef ListItemEditor =
    Future<String?> Function(
      BuildContext context,
      List<String> items,
      String? item,
    );

class ListEditView extends ConsumerStatefulWidget {
  final String title;
  final String? description;
  final List<String> items;
  final Widget Function(String item) titleBuilder;
  final Widget? Function(String item)? subtitleBuilder;
  final int? itemMaxLength;
  final String? Function(String item)? itemValidator;

  /// Used in place of a dialog with one field.
  final ListItemEditor? itemEditor;

  const ListEditView({
    super.key,
    required this.title,
    this.description,
    required this.items,
    required this.titleBuilder,
    this.subtitleBuilder,
    this.itemMaxLength,
    this.itemValidator,
    this.itemEditor,
  });

  @override
  ConsumerState<ListEditView> createState() => _ListEditViewState();
}

class _ListEditViewState extends EditViewState<ListEditView, String> {
  @override
  String get title => widget.title;

  @override
  String? get description => widget.description;

  @override
  List<String> get initialEntries => widget.items;

  @override
  String idOf(String entry) => entry;

  @override
  Widget buildTitle(String entry) => widget.titleBuilder(entry);

  @override
  Widget? buildSubtitle(String entry) {
    if (widget.itemValidator?.call(entry) case final error?) {
      return Text(error, style: TextStyle(color: context.colorScheme.error));
    }
    return widget.subtitleBuilder?.call(entry);
  }

  @override
  bool sameEntries(List<String> a, List<String> b) =>
      stringListEquality.equals(a, b);

  @override
  Object popResult(List<String> entries) => entries;

  @override
  Future<String?> showEntryEditor(String? entry) {
    if (widget.itemEditor case final editor?) {
      return editor(context, _entries, entry);
    }
    return showListEntryDialog(
      context,
      entries: _entries,
      entry: entry,
      itemMaxLength: widget.itemMaxLength,
      itemValidator: widget.itemValidator,
    );
  }

  @override
  Future<void> showQuickEdit(
    List<String> entries,
    ValueChanged<List<String>> onChanged,
  ) {
    return showListQuickEdit(
      context,
      title: widget.title,
      items: entries,
      itemMaxLength: widget.itemMaxLength,
      itemValidator: widget.itemValidator,
      onChanged: onChanged,
    );
  }
}

Future<String?> showListEntryDialog(
  BuildContext context, {
  required List<String> entries,
  String? entry,
  String? valueLabel,
  int? itemMaxLength,
  String? Function(String item)? itemValidator,
}) async {
  final appLocalizations = context.appLocalizations;
  final label = valueLabel ?? appLocalizations.value;

  String? validator(String? value) {
    final parsed = parseListInput(value ?? '', maxLength: itemMaxLength);
    if (!parsed.isValid) {
      return appLocalizations.maxLengthTip(label, itemMaxLength!);
    }
    if (parsed.entries.isEmpty) {
      return appLocalizations.emptyTip(label);
    }
    if (parsed.entries.length > 1) {
      return appLocalizations.singleValueTip(label);
    }
    final next = parsed.entries.single;
    if (next != entry && entries.contains(next)) {
      return appLocalizations.existsTip(label);
    }
    return itemValidator?.call(next);
  }

  final value = await dialogs.showCommonDialog<String>(
    child: InputDialog(
      title: entry == null ? appLocalizations.add : appLocalizations.edit,
      value: entry ?? '',
      hintText: label,
      keyboardType: TextInputType.text,
      corrects: false,
      maxLength: itemMaxLength,
      validator: validator,
    ),
  );
  return value == null ? null : parseListInput(value).entries.single;
}
