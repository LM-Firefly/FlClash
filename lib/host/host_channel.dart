import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:bridge/bridge.dart';
import 'package:fl_clash/common/constant.dart';
import 'package:fl_clash/common/path.dart';
import 'package:fl_clash/common/preferences.dart';
import 'package:fl_clash/common/print.dart';
import 'package:fl_clash/common/system.dart';
import 'package:fl_clash/core/api/frame_channel.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart';

import 'app_host.dart';
import 'run.dart';
import 'window_requests.dart';

/// The one connection of this isolate to the host.
final class _HostChannel implements FrameChannel {
  final HostLink _link;

  _HostChannel(this._link);

  @override
  late final Stream<Uint8List> frames = _link.frames();

  @override
  void send(List<int> frame) {
    if (!_link.send(frame: frame)) {
      throw StateError('The host has ended');
    }
  }

  @override
  Future<void> close() async => _link.dispose();
}

/// The former ones first: without its own the host would take those over again.
Future<void> resetSettings() async {
  if (!system.isDesktop) {
    await preferences.clearHosted();
  }
  await host.client.tell('settings.reset');
}

Future<bool> get hasDatabase async =>
    File(join(await appPath.dataDirPath, databaseFileName)).exists();

StreamSubscription<String>? _hostLog;
HostLink? _link;
Completer<void>? _released;
({String version, CoreDevice? core})? _started;
final _lost = Completer<void>();

/// Once the host was ended, and did not quit.
Future<void> get hostLost => _lost.future;

bool get isHostLost => _lost.isCompleted;

Future<void>? _proxyCleared;

/// Clears the system's proxy once, if it is still what the run set.
Future<void> clearProxyOfLostHost() =>
    _proxyCleared ??= host.cache.of(runTopic).value?.proxyIsOurs ?? false
    ? clearLeftProxy()
    : Future.value();

/// Ends the app with another host there, which starts it again.
Future<void> restartWithHost() async {
  final started = _started!;
  await startHost(version: started.version, core: started.core);
  host.client.windowRequests().listen((_) {});
  await host.client.send(HostApi.uiAgain());
  exit(0);
}

/// Tells once that the host reached the Core in this process, and closes with
/// their session.
Stream<void> attachCore(CoreFunctions functions) =>
    _link!.attachCore(functions: functions);

/// Clears the system's proxy, and completes when the app may end: once
/// [releaseHost] is done, or late if it never is.
Future<void> exitHost() async {
  if (!system.isDesktop) {
    return _link?.exit();
  }
  if (_link != null) {
    const wait = Duration(seconds: 3);
    final released = _released = Completer();
    try {
      await host.client.tell('host.quit');
      await released.future.timeout(wait, onTimeout: () {});
    } catch (_) {
      // The session ends before the end of its process is told.
      await hostLost.timeout(wait, onTimeout: () {});
      if (!isHostLost) {
        rethrow;
      }
    }
  }
  if (isHostLost) {
    await clearProxyOfLostHost();
  }
}

/// Saves what waits to be, and ends a Core the host started. On Android the host
/// goes on for the service.
Future<void> releaseHost() async {
  if (!system.isDesktop) {
    return _link?.released();
  }
  _released?.complete();
}

Future<HostLink> _connect(
  String version,
  CoreDevice? core,
  VoidCallback? onCopies,
) async {
  final isWindows = Platform.isWindows;
  assert(
    !isWindows || _link != null || !appPath.isAsked,
    'Only the host knows whether the data is beside the program.',
  );
  final link = await HostLink.connect(
    system: isWindows
        ? null
        : HostDirectories(
            data: await appPath.dataDirPath,
            cache: await appPath.cacheDirPath,
          ),
    version: version,
    app: Platform.resolvedExecutable,
    programs: appPath.executableDirPath,
    core: core,
    copies: () => onCopies?.call(),
  );
  if (link.portable() case HostDirectories(:final data, :final cache)) {
    appPath.keepIn(data: data, cache: cache);
  }
  unawaited(
    link.quit().then((quit) {
      if (quit) {
        exit(0);
      }
      commonPrint.log('the host was ended', logLevel: LogLevel.error);
      if (!_lost.isCompleted) {
        _lost.complete();
      }
    }),
  );
  return link;
}

/// Sets [host], which runs no Core without [core]. Whether the database opens
/// shows in [AppHost.open]. One that only [erases] stores no settings.
/// [onCopies] tells that the host copies data for minutes first.
Future<void> startHost({
  String version = '',
  CoreDevice? core,
  bool erases = false,
  VoidCallback? onCopies,
}) async {
  _started = (version: version, core: core);
  final HostLink link;
  if (system.isDesktop) {
    link = await _connect(version, core, onCopies);
  } else {
    // The host keeps its own lines, as it does those of the app.
    _hostLog ??= hostLog().listen((line) => debugPrint('[APP] $line'));
    final former = erases ? null : await preferences.hosted();
    link = HostLink.open(
      data: await appPath.dataDirPath,
      files: await appPath.homeDirPath,
      cache: await appPath.cacheDirPath,
      build: version,
      former: former == null ? null : json.encode(former),
      core: core,
    );
  }
  _link = link;
  host = AppHost(_HostChannel(link), version: version);
}
