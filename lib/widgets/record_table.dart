import 'package:collection/collection.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/ui/ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class RecordColumn<T> {
  final TableColumn layout;
  final Widget Function(BuildContext context, T item) cell;
  final Comparable<Object> Function(T item)? sortKey;
  final bool descendingFirst;

  const RecordColumn(
    this.layout, {
    required this.cell,
    this.sortKey,
    this.descendingFirst = false,
  });

  String get id => layout.id;
}

typedef RecordSort = ({String columnId, bool descending});

/// The first tap sorts the way the column reads best, the second flips it and
/// the third gives the list its own order back.
RecordSort? nextRecordSort<T>(RecordSort? sort, RecordColumn<T> column) {
  final first = column.descendingFirst;
  if (sort == null || sort.columnId != column.id) {
    return (columnId: column.id, descending: first);
  }
  if (sort.descending == first) {
    return (columnId: column.id, descending: !first);
  }
  return null;
}

class RecordSorter<T> {
  List<T>? _source;
  RecordSort? _sortedBy;
  List<T> _sorted = const [];

  List<T> sort(List<T> items, List<RecordColumn<T>> columns, RecordSort? sort) {
    final sortKey = sort == null
        ? null
        : columns
              .firstWhereOrNull((column) => column.id == sort.columnId)
              ?.sortKey;
    if (sort == null || sortKey == null) {
      _source = null;
      _sorted = const [];
      return items;
    }
    if (identical(_source, items) && _sortedBy == sort) {
      return _sorted;
    }
    final keys = [for (final item in items) sortKey(item)];
    final direction = sort.descending ? -1 : 1;
    // Sorting indexes keeps ties in their shown order; collection's
    // mergeSort is stable too but measured over ten times slower.
    final order = List.generate(items.length, (index) => index)
      ..sort((a, b) {
        final compared = keys[a].compareTo(keys[b]);
        return compared != 0 ? direction * compared : a - b;
      });
    _source = items;
    _sortedBy = sort;
    return _sorted = [for (final index in order) items[index]];
  }
}

/// Holds the widths a table's columns are dragged to and keeps them in the
/// app settings once a drag ends.
mixin TableColumnWidthsMixin<T extends ConsumerStatefulWidget>
    on ConsumerState<T> {
  String get tableId;

  late Map<String, double> _dragged =
      ref.read(appSettingProvider).tableColumnWidths[tableId] ?? const {};
  final _widths = ValueNotifier<List<double>>(const []);
  List<TableColumn> _columns = const [];
  double _tableWidth = 0;

  ValueListenable<List<double>> get columnWidths => _widths;

  @override
  void dispose() {
    _widths.dispose();
    super.dispose();
  }

  void layOutColumns(List<TableColumn> columns, double width) {
    _columns = columns;
    _tableWidth = width;
    _dragTo(_dragged);
  }

  void _dragTo(Map<String, double> dragged) {
    _dragged = dragged;
    final widths = tableColumnWidths(_columns, _tableWidth, dragged);
    if (!listEquals(widths, _widths.value)) {
      _widths.value = widths;
    }
  }

  void resizeColumn(int boundary, double delta) => _dragTo(
    resizedTableColumns(_columns, _widths.value, _dragged, boundary, delta),
  );

  void resetColumnWidths() {
    _dragTo(const {});
    saveColumnWidths();
  }

  void saveColumnWidths() {
    final widths = _dragged;
    ref
        .read(appSettingProvider.notifier)
        .update(
          (state) => state.copyWith(
            tableColumnWidths: {...state.tableColumnWidths, tableId: widths}
              ..removeWhere((_, widths) => widths.isEmpty),
          ),
        );
  }
}

const recordCellInset = 8.0;

class RecordTableHeader<T> extends StatelessWidget {
  final List<RecordColumn<T>> columns;
  final ValueListenable<List<double>> widths;
  final double height;
  final ShapeDecoration fill;
  final RecordSort? sort;

  /// Null for a column the rows are not sorted by.
  final VoidCallback? Function(RecordColumn<T> column) onSort;
  final void Function(int boundary, double delta) onResize;
  final VoidCallback onResizeEnd;
  final VoidCallback onReset;

  const RecordTableHeader({
    super.key,
    required this.columns,
    required this.widths,
    required this.height,
    required this.fill,
    required this.sort,
    required this.onSort,
    required this.onResize,
    required this.onResizeEnd,
    required this.onReset,
  });

  @override
  Widget build(BuildContext context) {
    final layouts = [for (final column in columns) column.layout];
    final style = AppTextStyle.caption1
        .of(context, emphasized: true)
        .copyWith(color: context.colorScheme.onSurfaceVariant);
    return DecoratedBox(
      decoration: fill,
      child: Surface.transparent(
        shape: fill.shape as OutlinedBorder,
        clipBehavior: Clip.antiAlias,
        child: TableColumnResizer(
          columns: layouts,
          widths: widths,
          onResize: onResize,
          onResizeEnd: onResizeEnd,
          onReset: onReset,
          child: TableCells(
            columns: layouts,
            widths: widths,
            height: height,
            inset: 0,
            cells: [
              for (final column in columns)
                RecordHeaderCell(
                  label: column.layout.label,
                  end: column.layout.end,
                  style: style,
                  inset: recordCellInset,
                  descending: sort?.columnId == column.id
                      ? sort?.descending
                      : null,
                  onTap: onSort(column),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class RecordTableCells<T> extends StatelessWidget {
  final List<RecordColumn<T>> columns;
  final ValueListenable<List<double>> widths;
  final double height;
  final T item;

  const RecordTableCells({
    super.key,
    required this.columns,
    required this.widths,
    required this.height,
    required this.item,
  });

  @override
  Widget build(BuildContext context) {
    return DefaultTextStyle.merge(
      style: AppTextStyle.footnote.of(context),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      child: TableCells(
        columns: [for (final column in columns) column.layout],
        widths: widths,
        height: height,
        inset: recordCellInset,
        cells: [for (final column in columns) column.cell(context, item)],
      ),
    );
  }
}

class RecordNumber extends StatelessWidget {
  final String text;
  final bool muted;

  const RecordNumber(this.text, {super.key, this.muted = false});

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: TextStyle(
        fontFeatures: const [FontFeature.tabularFigures()],
        color: muted ? context.colorScheme.onSurfaceVariant : null,
      ),
    );
  }
}

class RecordHeaderCell extends StatelessWidget {
  final String label;
  final bool end;
  final TextStyle style;
  final double inset;

  /// Null unless the rows are sorted by this column.
  final bool? descending;
  final VoidCallback? onTap;

  const RecordHeaderCell({
    super.key,
    required this.label,
    required this.end,
    required this.style,
    required this.inset,
    required this.descending,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final descending = this.descending;
    final color = descending == null
        ? style.color
        : context.colorScheme.onSurface;
    final content = Padding(
      padding: EdgeInsets.symmetric(horizontal: inset),
      child: Row(
        mainAxisAlignment: end
            ? MainAxisAlignment.end
            : MainAxisAlignment.start,
        spacing: 2,
        children: [
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style.copyWith(color: color),
            ),
          ),
          if (descending != null)
            GlyphIcon(
              descending ? AppGlyphs.arrowDown : AppGlyphs.arrowUp,
              size: 12,
              color: color,
            ),
        ],
      ),
    );
    final onTap = this.onTap;
    if (onTap == null) {
      return content;
    }
    return PressSurface(
      fill: Colors.transparent,
      shape: AppShape.all(AppCorner.none),
      childFills: true,
      onPressed: onTap,
      child: SizedBox.expand(child: content),
    );
  }
}
