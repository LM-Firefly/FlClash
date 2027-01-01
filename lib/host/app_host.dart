import 'dart:async';

import 'package:fl_clash/common/dialog.dart';
import 'package:fl_clash/common/print.dart';
import 'package:fl_clash/core/api/dto.dart';
import 'package:fl_clash/core/api/errors.dart';
import 'package:fl_clash/core/api/frame_channel.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';

import 'app_update.dart';
import 'host_cache.dart';
import 'host_client.dart';
import 'probes.dart';
import 'run.dart';
import 'settings.dart';
import 'state_rows.dart';
import 'web_dav.dart';

final profilesTopic = HostTopic<List<Profile>>(
  'profiles',
  (json) => rowsOf(json, profileOf),
);

final tablesTopic = HostTopic<Map<String, int>>(
  'tables',
  (json) => Map<String, int>.from(json! as JsonMap),
);

final usageTopic = HostTopic<int>('usage', (json) => json! as int);

bool areSettingsDamaged(Object error) => switch (error) {
  CoreMethodException(kind: 'unavailable', details: {'target': 'settings'}) =>
    true,
  _ => false,
};

/// The app's side of `services/host`, which alone opens `database.sqlite` and
/// `usage.sqlite` and changes the files a row names.
final class AppHost {
  final FrameChannel _channel;
  final HostClient client;
  final HostCache cache;

  AppHost._(this._channel, this.client, this.cache);

  factory AppHost(FrameChannel channel, {required String version}) {
    final client = HostClient(channel, clientVersion: version);
    final cache = HostCache(client, [
      profilesTopic,
      tablesTopic,
      usageTopic,
      ...settingsTopics,
      ...runTopics,
      webDavTopic,
      appUpdateTopic,
      probesTopic,
      rememberedTopic,
    ]);
    final host = AppHost._(channel, client, cache);
    cache.of(unsavedTopic).addListener(host._followUnsaved);
    return host;
  }

  String? _fault;
  bool _erased = false;

  void _followUnsaved() {
    final fault = cache.of(unsavedTopic).value;
    if (fault != null && fault != _fault) {
      commonPrint.log(
        'The settings were not saved: $fault',
        logLevel: LogLevel.error,
      );
      dialogs.showSettingsNotSaved();
    }
    _fault = fault;
  }

  Future<void> open() async {
    final profiles = cache.of(profilesTopic);
    final opened = Completer<void>();
    void check() {
      if (cache.isComplete && !opened.isCompleted) {
        opened.complete();
      }
    }

    profiles.addListener(check);
    unawaited(
      cache.follow().then<void>(
        (_) {},
        onError: (Object error, StackTrace s) {
          if (!opened.isCompleted) {
            opened.completeError(error, s);
            return;
          }
          commonPrint.log(
            'The host stopped sending: ${compactError(error)}',
            logLevel: LogLevel.warning,
          );
        },
      ),
    );
    try {
      await opened.future;
    } finally {
      profiles.removeListener(check);
    }
  }

  Future<void> set<T>(HostTopic<T> topic, T held, T value) =>
      cache.change(cache.of(topic), (_) => value, (
        method: 'settings.edit',
        params: {'set': settingChanges(topic.name, held, value)},
        decode: (_) {},
      ));

  /// Fails unless every change so far is saved. After [erase] there is none.
  Future<void> flushSettings() async {
    if (_erased) {
      return;
    }
    await client.tell('settings.flush');
  }

  /// Also works where the database did not open, and nothing does afterwards.
  Future<void> erase() async {
    _erased = true;
    await client.tell('state.erase');
  }

  /// What [read] answers now and after each write to one of [tables].
  Stream<T> watch<T>(Set<String> tables, Future<T> Function() read) => _watch(
    cache.of(tablesTopic),
    (counts) => [for (final table in tables) counts?[table]],
    read,
  );

  Stream<T> watchUsage<T>(Future<T> Function() read) =>
      _watch(cache.of(usageTopic), (writes) => [writes], read);

  static Stream<T> _watch<T, C>(
    HostValue<C> counts,
    List<int?> Function(C? value) of,
    Future<T> Function() read,
  ) {
    late final StreamController<T> controller;
    List<int?>? seen;
    var reading = false;
    var again = false;

    Future<void> refresh() async {
      if (reading) {
        again = true;
        return;
      }
      reading = true;
      do {
        again = false;
        try {
          final value = await read();
          if (!controller.isClosed && !again) {
            controller.add(value);
          }
        } catch (error, stackTrace) {
          if (!controller.isClosed) {
            controller.addError(error, stackTrace);
          }
        }
      } while (again && !controller.isClosed);
      reading = false;
    }

    void check() {
      if (controller.isPaused) {
        return;
      }
      final now = of(counts.value);
      if (seen case final last? when _same(last, now)) {
        return;
      }
      seen = now;
      unawaited(refresh());
    }

    controller = StreamController<T>(
      onListen: () {
        counts.addListener(check);
        check();
      },
      onResume: check,
      onCancel: () {
        counts.removeListener(check);
        return controller.close();
      },
    );
    return controller.stream;
  }

  static bool _same(List<int?> a, List<int?> b) {
    for (final (index, value) in a.indexed) {
      if (value != b[index]) {
        return false;
      }
    }
    return true;
  }

  Future<void> close() async {
    await client.close();
    await _channel.close();
  }
}

AppHost? _host;

AppHost get host => _host ?? (throw StateError('The host is not open'));

bool get hasHost => _host != null;

set host(AppHost? value) => _host = value;
