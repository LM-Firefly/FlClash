import 'dart:async';

import 'package:collection/collection.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/api/dto.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/host/app_host.dart';
import 'package:fl_clash/host/generated/host_api.dart' show HostApi;
import 'package:fl_clash/host/host_client.dart';
import 'package:fl_clash/host/probes.dart';
import 'package:flutter/foundation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'app.dart';
import 'config.dart';

part 'generated/probes.g.dart';

@Riverpod(keepAlive: true)
WatchedProbes watchedProbes(Ref ref) {
  final watched = WatchedProbes(ref.read(appVisibleProvider));
  ref.listen(appVisibleProvider, (_, shown) => watched.shown = shown);
  return watched;
}

enum ProbeKind { services, outbounds, qualities }

/// Tells the host all that the open pages show, once for the changes of a turn.
class WatchedProbes {
  WatchedProbes(this._shown);

  static const _equality = DeepCollectionEquality();

  final _watchers = <(ProbeKind, String), int>{};
  bool _shown;
  JsonMap _told = const {};
  var _isDue = false;

  set shown(bool shown) {
    _shown = shown;
    _tell();
  }

  void watch(ProbeKind kind, String target) {
    _watchers.update((kind, target), (count) => count + 1, ifAbsent: () => 1);
    _tell();
  }

  void unwatch(ProbeKind kind, String target) {
    final left = (_watchers[(kind, target)] ?? 0) - 1;
    if (left > 0) {
      _watchers[(kind, target)] = left;
    } else {
      _watchers.remove((kind, target));
    }
    _tell();
  }

  void _tell() {
    if (_isDue || !hasHost) {
      return;
    }
    _isDue = true;
    scheduleMicrotask(() {
      _isDue = false;
      final call = HostApi.probeWatch(
        shown: _watchers.isEmpty ? null : _shown,
        services: _watched(ProbeKind.services),
        outbounds: _watched(ProbeKind.outbounds),
        qualities: _watched(ProbeKind.qualities),
      );
      if (!_equality.equals(_told, call.params)) {
        _told = call.params;
        _run(call);
      }
    });
  }

  List<String>? _watched(ProbeKind kind) {
    final targets = [
      for (final (of, target) in _watchers.keys)
        if (of == kind) target,
    ]..sort();
    return targets.isEmpty ? null : targets;
  }

  void refresh(ProbeKind kind, Iterable<String> targets) {
    final all = targets.toList();
    _run(switch (kind) {
      ProbeKind.services => HostApi.probeRefresh(services: all),
      ProbeKind.outbounds => HostApi.probeRefresh(outbounds: all),
      ProbeKind.qualities => HostApi.probeRefresh(qualities: all),
    });
  }

  void resumed() => _run(HostApi.probeResumed());

  static void _run(HostCall<void> call) {
    if (!hasHost) {
      return;
    }
    unawaited(
      host.client.send(call).catchError((Object error) {
        commonPrint.log(
          '${call.method} failed: ${compactError(error)}',
          logLevel: LogLevel.warning,
        );
      }),
    );
  }
}

/// Shows what the host found for each target, and has it look for as long as a
/// widget watches one.
mixin RoutedProbe<K, E> on AnyNotifier<Map<String, E>, Map<String, E>> {
  ProbeKind get kind;

  String idOf(K target);

  Map<String, E> stateOf(Probes probes);

  WatchedProbes get _watched => ref.read(watchedProbesProvider);

  Map<String, E> follow() => stateOf(
    followTopic(
      ref,
      probesTopic,
      usual: Probes.initial,
      show: (probes) => state = stateOf(probes),
    ),
  );

  @override
  bool updateShouldNotify(Map<String, E> previous, Map<String, E> next) =>
      !mapEquals(previous, next);

  void watch(K target) => _watched.watch(kind, idOf(target));

  void unwatch(K target) => _watched.unwatch(kind, idOf(target));

  void refresh(Iterable<K> targets) =>
      _watched.refresh(kind, targets.map(idOf));
}
