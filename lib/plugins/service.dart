import 'dart:async';
import 'dart:convert';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/api/channels/android_frames.dart';
import 'package:fl_clash/core/api/channels/ffi_channel.dart';
import 'package:fl_clash/core/api/channels/method_channel_channel.dart';
import 'package:fl_clash/core/api/frame_channel.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// The run a run command settled to: the options it uses, and since when it runs.
typedef ServiceRun = ({VpnOptions options, DateTime startedAt});

/// One command to the Android service; a run command carries the options it is established with.
sealed class ServiceCommand {
  const ServiceCommand(this.method);

  final String method;
}

sealed class RunServiceCommand extends ServiceCommand {
  const RunServiceCommand(super.method, this.options);

  final VpnOptions options;
}

final class StartService extends RunServiceCommand {
  const StartService(VpnOptions options) : super('start', options);
}

final class RestartService extends RunServiceCommand {
  const RestartService(VpnOptions options) : super('restart', options);
}

final class StopService extends ServiceCommand {
  const StopService() : super('stop');
}

abstract mixin class ServiceListener {
  /// [revision] is the command the stop answers; whether it still matters is the listener's call.
  void onServiceStopped(int revision, [ServiceStartFailure? failure]) {}

  void onUsageKept() {}
}

class Service {
  static Service? _instance;
  late MethodChannel methodChannel;
  static const _coreChannel = MethodChannel('$packageName/core');

  @visibleForTesting
  static SessionFrameChannel Function(
    MethodChannel coreChannel, {
    void Function(int session)? onSession,
  })
  framesFactory = createAndroidFrames;

  /// The frames of the Core's JSON-RPC session.
  late final SessionFrameChannel frames = framesFactory(
    _coreChannel,
    onSession: _attachSession,
  );

  final ObserverList<ServiceListener> _listeners =
      ObserverList<ServiceListener>();

  int _commandRevision = 0;

  /// The newest command sent, read right after a send to learn its number.
  int get commandRevision => _commandRevision;

  @visibleForTesting
  static void resetInstance() {
    _instance = null;
  }

  factory Service() {
    _instance ??= Service._internal();
    return _instance!;
  }

  Service._internal() {
    methodChannel = const MethodChannel('$packageName/service');
    methodChannel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'event':
          final channel = frames;
          if (channel is MethodChannelFrameChannel) {
            channel.receive(call.arguments as Uint8List);
          }
          break;
        case 'stopped':
          final report = call.arguments as Map<Object?, Object?>;
          final revision = report['revision'];
          if (revision is! int) {
            break;
          }
          final failure = ServiceStartFailure.fromCode(report['failure']);
          _dispatch(
            'stop report',
            (listener) => listener.onServiceStopped(revision, failure),
          );
          break;
        case 'usageKept':
          _dispatch('usage report', (listener) => listener.onUsageKept());
          break;
        default:
          throw MissingPluginException();
      }
    });
  }

  void _dispatch(String label, void Function(ServiceListener) deliver) {
    for (final listener in List.of(_listeners)) {
      try {
        deliver(listener);
      } catch (error) {
        commonPrint.log(
          'Unable to dispatch Android $label: $error',
          logLevel: LogLevel.error,
        );
      }
    }
  }

  /// A run settles to the run the service adopted for it, null when it did not start.
  Future<ServiceRun?> send(ServiceCommand command) async {
    final adopted = await methodChannel.invokeMethod<String>(command.method, {
      'revision': ++_commandRevision,
      if (command case RunServiceCommand(:final options))
        'options': json.encode(options),
    });
    if (adopted == null) {
      return null;
    }
    final run = json.decode(adopted) as Map<String, Object?>;
    return (
      options: VpnOptions.fromJson(run['options'] as Map<String, Object?>),
      startedAt: DateTime.fromMillisecondsSinceEpoch(run['startedAt'] as int),
    );
  }

  Future<String> init() async {
    return await methodChannel.invokeMethod<String>(
          'init',
          frames is FfiFrameChannel ? 'ffi' : 'method',
        ) ??
        '';
  }

  /// Tells the platform which session the engine owns, so that it ends with the engine.
  void _attachSession(int session) {
    unawaited(
      methodChannel.invokeMethod<void>('session', session).catchError((
        Object error,
      ) {
        commonPrint.log(
          'Unable to report the Core session: $error',
          logLevel: LogLevel.debug,
        );
      }),
    );
  }

  Future<String> syncState(SharedState state) async {
    return await methodChannel.invokeMethod<String>(
          'syncState',
          json.encode(state),
        ) ??
        '';
  }

  Future<void> _recordingSwitch = Future.value();

  Future<void> setUsageRecording(bool on) {
    final sent = _recordingSwitch.then(
      (_) => methodChannel.invokeMethod<void>('setUsageRecording', on),
    );
    _recordingSwitch = sent.catchError((_) {});
    return sent;
  }

  Future<void> collectUsage() =>
      methodChannel.invokeMethod<void>('collectUsage');

  Future<List<String>> listUsage() async =>
      await methodChannel.invokeListMethod<String>('listUsage') ?? const [];

  Future<String> readUsage(String file) async =>
      (await methodChannel.invokeMethod<String>('readUsage', file))!;

  Future<void> dropUsage(String file) {
    return methodChannel.invokeMethod<void>('dropUsage', file);
  }

  Future<void> clearUsage() => methodChannel.invokeMethod<void>('clearUsage');

  Future<bool> shutdown() async {
    return await methodChannel.invokeMethod<bool>('shutdown') ?? true;
  }

  Future<DateTime?> getRunTime() async {
    final ms = await methodChannel.invokeMethod<int>('getRunTime') ?? 0;
    if (ms == 0) {
      return null;
    }
    return DateTime.fromMillisecondsSinceEpoch(ms);
  }

  bool get hasListeners {
    return _listeners.isNotEmpty;
  }

  void addListener(ServiceListener listener) {
    _listeners.add(listener);
  }

  void removeListener(ServiceListener listener) {
    _listeners.remove(listener);
  }
}

@visibleForTesting
Service? debugService;

Service? get service => debugService ?? (system.isAndroid ? Service() : null);
