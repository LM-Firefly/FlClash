import 'dart:async';

import 'package:fl_clash/common/print.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:flutter/foundation.dart';

import 'host_client.dart';

final class HostTopic<T> {
  final String name;
  final T Function(Object? json) decode;

  const HostTopic(this.name, this.decode);

  _TopicValue<T> _open() => _TopicValue(decode);
}

/// What the host last said, with the edits it has not shown yet.
sealed class HostValue<T> extends ChangeNotifier
    implements ValueListenable<T?> {
  final List<_Edit<T>> _edits = [];
  T? _base;
  T? _value;
  bool _given = false;
  int _rev = 0;

  @override
  T? get value => _value;

  void _confirm(int rev) {
    _rev = rev;
    _edits.removeWhere((edit) {
      final confirmed = edit.confirmed;
      return confirmed != null && confirmed <= rev;
    });
  }

  void _refresh() {
    if (!_given) {
      return;
    }
    final value = _edits.fold<T>(
      _base as T,
      (value, edit) => edit.apply(value),
    );
    if (value != _value) {
      _value = value;
      notifyListeners();
    }
  }
}

final class _TopicValue<T> extends HostValue<T> {
  final T Function(Object? json) _decode;

  _TopicValue(this._decode);

  void _receive(Object? json) {
    _base = _decode(json);
    _given = true;
  }
}

final class HostRows<T> extends HostValue<T> {
  final HostCache _cache;
  final Future<T> Function() _query;

  HostRows(this._cache, this._query);

  /// Confirms only the edits made before it begins: it may miss a later one.
  Future<T> read() async {
    final rev = _cache.rev;
    final rows = await _query();
    if (rev >= _rev) {
      _base = rows;
      _given = true;
      _confirm(rev);
      _refresh();
    }
    return _value as T;
  }
}

final class _Edit<T> {
  final T Function(T value) apply;
  int? confirmed;

  _Edit(this.apply);
}

/// A read-only copy of the host's topics. A value it hands out changes at once
/// with an edit and goes back only if the host refuses it.
final class HostCache {
  final HostClient _client;
  final Map<String, _TopicValue<Object?>> _values;
  final List<({int rev, Completer<void> shown})> _awaited = [];
  bool _ended = false;
  int _rev = 0;

  HostCache(this._client, Iterable<HostTopic<Object?>> topics)
    : _values = {for (final topic in topics) topic.name: topic._open()};

  HostValue<T> of<T>(HostTopic<T> topic) =>
      _values[topic.name]! as HostValue<T>;

  int get rev => _rev;

  bool get isComplete => _values.values.every((value) => value._given);

  /// Takes updates until the session ends, and fails with why it did, or with
  /// why the first value of a topic cannot be read.
  Future<void> follow() async {
    try {
      await for (final update in _client.updates()) {
        _receive(update);
      }
    } finally {
      _ended = true;
      _complete((_) => true);
    }
  }

  void _complete(bool Function(int rev) isShown) =>
      _awaited.removeWhere((awaited) {
        final shown = isShown(awaited.rev);
        if (shown) {
          awaited.shown.complete();
        }
        return shown;
      });

  /// For what only the host can work out. Completes once the topics show it.
  Future<R> settle<R>(HostCall<R> call) async {
    final (:rev, :result) = await _client.command(
      call.method,
      params: call.params,
      decode: call.decode,
    );
    if (rev > _rev && !_ended) {
      final shown = Completer<void>();
      _awaited.add((rev: rev, shown: shown));
      await shown.future;
    }
    return result;
  }

  /// [apply] runs over newer values too, and leaves one that has the change.
  Future<R> change<T, R>(
    HostValue<T> value,
    T Function(T value) apply,
    HostCall<R> call,
  ) async {
    final edit = _Edit<T>(apply);
    value._edits.add(edit);
    value._refresh();
    try {
      final (:rev, :result) = await _client.command(
        call.method,
        params: call.params,
        decode: call.decode,
      );
      edit.confirmed = rev;
      value._confirm(value._rev);
      return result;
    } catch (_) {
      value._edits.remove(edit);
      rethrow;
    } finally {
      value._refresh();
    }
  }

  void _receive(HostUpdate update) {
    _rev = update.rev;
    for (final MapEntry(key: name, value: json) in update.topics.entries) {
      final value = _values[name];
      try {
        value?._receive(json);
      } catch (error) {
        if (!value!._given) {
          rethrow;
        }
        commonPrint.log(
          'The host sent $name in a form unknown here: $error',
          logLevel: LogLevel.error,
        );
      }
    }
    for (final value in _values.values) {
      value._confirm(_rev);
      value._refresh();
    }
    _complete((rev) => rev <= _rev);
  }
}
