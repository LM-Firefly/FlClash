extension ListExt<T> on List<T> {
  void truncate(int maxLength) {
    if (maxLength == 0) {
      return;
    }
    if (length > maxLength) {
      removeRange(0, length - maxLength);
    }
  }

  List<T> copyAndReorder(int oldIndex, int newIndex) {
    final newList = List<T>.from(this);
    final item = newList.removeAt(oldIndex);
    newList.insert(newIndex, item);
    return newList;
  }

  T safeLast(T defaultValue) {
    if (isNotEmpty) {
      return last;
    }
    return defaultValue;
  }

  void addOrRemove(T value) {
    if (contains(value)) {
      remove(value);
    } else {
      add(value);
    }
  }
}

abstract interface class HasId {
  int get id;
}

/// Each gives the same rows again when run over its own result.
extension RowsExt<T extends HasId> on List<T> {
  T? byId(int id) {
    for (final row in this) {
      if (row.id == id) return row;
    }
    return null;
  }

  List<T> without(Set<int> ids) => [
    for (final row in this)
      if (!ids.contains(row.id)) row,
  ];

  List<T> changed(int id, T Function(T row) change) => [
    for (final row in this) row.id == id ? change(row) : row,
  ];

  List<T> inserted(List<T> added, {int? after}) {
    final at = after == null ? 0 : indexWhere((row) => row.id == after) + 1;
    if (after != null && at == 0) {
      return this;
    }
    return [
      ...take(at),
      for (final row in added)
        if (byId(row.id) == null) row,
      ...skip(at),
    ];
  }

  List<T> moved(int id, {int? after}) {
    final row = byId(id);
    if (row == null || (after != null && byId(after) == null)) {
      return this;
    }
    return without({id}).inserted([row], after: after);
  }

  List<T> arranged(List<int> ids) => [
    for (final id in ids) ?byId(id),
    ...without(ids.toSet()),
  ];
}

extension SetExt<T> on Set<T> {
  void addOrRemove(T value) {
    if (contains(value)) {
      remove(value);
    } else {
      add(value);
    }
  }
}

const _fewNames = 3;

extension NamesExt on List<String> {
  /// For a sentence, which a long list would bury.
  String get fewNamed =>
      length > _fewNames ? '${take(_fewNames).join(', ')}…' : join(', ');
}
