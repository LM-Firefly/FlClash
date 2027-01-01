import 'dart:async';

import 'package:collection/collection.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/api/dto.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/host/app_host.dart';
import 'package:fl_clash/host/generated/host_api.dart';
import 'package:fl_clash/host/host_cache.dart';
import 'package:fl_clash/host/host_client.dart';
import 'package:prism_ui/banner.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

void _reportReread(Object error, StackTrace stackTrace) {
  commonPrint.log(
    'Database read-back failed: ${compactError(error)}, $stackTrace',
    logLevel: LogLevel.warning,
  );
}

void reportOptimisticFailure(Object error, StackTrace stackTrace) {
  commonPrint.log(
    'Optimistic database write failed: ${compactError(error)}, $stackTrace',
    logLevel: LogLevel.warning,
  );
  dialogs.showBanner(
    currentAppLocalizations.databaseWriteFailedTip,
    level: BannerLevel.error,
  );
}

mixin OptimisticMixin<T> on AsyncNotifierMixin<T> {
  HostRows<T>? _rows;

  @override
  bool updateShouldNotify(AsyncValue<T> previous, AsyncValue<T> next) =>
      previous.hasError != next.hasError ||
      !const DeepCollectionEquality().equals(previous.value, next.value);

  Stream<T> settled(String table, Future<T> Function() query) {
    final rows = _rows ??= HostRows(host.cache, query);
    void show() => value = rows.value as T;
    rows.addListener(show);
    ref.onDispose(() => rows.removeListener(show));
    return host.watch({table}, rows.read).map((_) => rows.value as T);
  }

  void optimistic(T Function(T value) apply, HostCall<Object?> call) {
    unawaited(optimisticAsync(apply, call).catchError(reportOptimisticFailure));
  }

  Future<void> optimisticAsync(
    T Function(T value) apply,
    HostCall<Object?> call,
  ) async {
    final rows = _rows!;
    try {
      await host.cache.change(rows, apply, call);
    } catch (_) {
      // Without an answer the host may have made the change all the same.
      unawaited(rows.read().then<void>((_) {}).catchError(_reportReread));
      rethrow;
    }
  }

  /// Null when the host changed nothing.
  Future<T?> confirmed(HostCall<Object?> call) async {
    final rows = _rows!;
    final isDone = await host.cache.settle(call) != false;
    return isDone ? rows.read() : null;
  }
}

typedef InsertRows = HostCall<Object?> Function({required List<RowRun> runs});

mixin OptimisticListMixin<E extends HasId> on OptimisticMixin<List<E>> {
  @override
  List<E> get value => state.value ?? const [];

  void delete(int id, HostCall<Object?> Function({required int id}) call) =>
      optimistic((rows) => rows.without({id}), call(id: id));

  void deleteAll(
    Iterable<int> ids,
    HostCall<Object?> Function({required List<int> ids}) call,
  ) {
    final gone = ids.toSet();
    optimistic((rows) => rows.without(gone), call(ids: gone.toList()));
  }

  void insertEach(
    Map<int, E> copies,
    JsonMap Function(E row) encode,
    InsertRows call,
  ) {
    final runs = [
      for (final row in value)
        if (copies[row.id] case final copy?) (after: row.id, copy: copy),
    ];
    if (runs.isEmpty) {
      return;
    }
    optimistic(
      (rows) => runs.fold(
        rows,
        (rows, run) => rows.inserted([run.copy], after: run.after),
      ),
      call(
        runs: [
          for (final (:after, :copy) in runs)
            RowRun(after: after, rows: [encode(copy)]),
        ],
      ),
    );
  }

  void insert(
    List<E> added,
    JsonMap Function(E row) encode,
    InsertRows call, {
    int? after,
  }) => optimistic(
    (rows) => rows.inserted(added, after: after),
    call(
      runs: [RowRun(after: after, rows: added.map(encode).toList())],
    ),
  );

  void move(
    int oldIndex,
    int newIndex,
    HostCall<Object?> Function({required int id, int? after}) call,
  ) {
    final next = value.copyAndReorder(oldIndex, newIndex);
    final id = next[newIndex].id;
    final after = newIndex == 0 ? null : next[newIndex - 1].id;
    optimistic(
      (rows) => rows.moved(id, after: after),
      call(id: id, after: after),
    );
  }

  void arrange(
    int oldIndex,
    int newIndex,
    HostCall<Object?> Function({required List<int> ids}) call,
  ) {
    final ids = [
      for (final row in value.copyAndReorder(oldIndex, newIndex)) row.id,
    ];
    optimistic((rows) => rows.arranged(ids), call(ids: ids));
  }
}
