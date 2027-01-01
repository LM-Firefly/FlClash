import 'package:collection/collection.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/ui/ui.dart';
import 'package:flutter/foundation.dart';

@immutable
class RecordFilterState {
  final List<RecordFilter> filters;

  const RecordFilterState({this.filters = const []});
}

class RecordFilterController<T> extends ValueNotifier<RecordFilterState> {
  final List<RecordFacet<T>> facets;

  final _keywords = ValueNotifier<List<ScaffoldKeyword>>(const []);

  RecordFilterController({required this.facets})
    : super(const RecordFilterState());

  List<RecordFilter> get filters => value.filters;

  bool get isFiltering => filters.isNotEmpty;

  RecordFacet<T>? facetOf(RecordFacetKind kind) =>
      facets.firstWhereOrNull((facet) => facet.kind == kind);

  void remove(RecordFilter filter) {
    if (filters.contains(filter)) {
      _setFilters([...filters]..remove(filter));
    }
  }

  void replaceAll(List<RecordFilter> filters) => _setFilters(filters);

  ValueListenable<List<ScaffoldKeyword>> get keywords => _keywords;

  void _setFilters(List<RecordFilter> filters) {
    value = RecordFilterState(filters: filters);
    _updateKeywords();
  }

  void _updateKeywords() {
    _keywords.value = [
      for (final filter in filters)
        ScaffoldKeyword(
          key: filter,
          label: facetOf(filter.kind)?.label(filter.value) ?? filter.value,
          onDeleted: () => remove(filter),
        ),
    ];
  }

  List<T> apply(List<T> items) =>
      isFiltering ? items.whereFilters(facets, filters).toList() : items;

  @override
  void dispose() {
    _keywords.dispose();
    super.dispose();
  }
}
