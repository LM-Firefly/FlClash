import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/plugins/service.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

import 'api/core_api.dart';
import 'api/core_client.dart';
import 'api/frame_channel.dart';
import 'api/rpc_core_api.dart';
import 'backend.dart';
import 'desktop/model.dart';
import 'error_message.dart';

class CoreLib extends CoreBackend {
  static CoreLib? _instance;

  final Service _service;

  @override
  final CoreApi api;

  final StreamController<String> _crashController =
      StreamController<String>.broadcast();
  late final StreamSubscription<ChannelEvent> _sessionEvents;
  bool _connected = false;
  Future<CoreLifecycleResult>? _closeOperation;
  Future<void> _lastOperation = Future<void>.value();
  int _lifecycleRevision = 0;
  Object? _sessionIntent;

  bool get _closed => _closeOperation != null;

  bool get _wantsSession => _sessionIntent != null;

  @visibleForTesting
  CoreLib.scoped(this._service, {CoreApi? api})
    : api = api ?? RpcCoreApi(CoreClient(_service.frames)) {
    _watchSession();
  }

  @override
  Stream<String> get crashes => _crashController.stream;

  void _watchSession() {
    _sessionEvents = _service.frames.events.listen((event) {
      if (event is ChannelDisconnected && _connected && !_closed) {
        _crashController.add(
          coreSessionLostMessage(event.error, currentAppLocalizations),
        );
      }
    });
  }

  factory CoreLib() => _instance ??= CoreLib.scoped(service!);

  /// Runs one transition at a time, so a stop or close waits for a start in
  /// flight to give back what it had already opened.
  Future<CoreLifecycleResult> _enqueue(
    Future<CoreLifecycleResult> Function(int revision) transition,
  ) {
    final revision = ++_lifecycleRevision;
    final result = _lastOperation.then((_) => transition(revision));
    _lastOperation = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  Future<CoreLifecycleResult> _requestRun(
    Future<CoreLifecycleResult> Function(int, Object) transition,
  ) {
    if (_closed) {
      return Future.error(StateError('Core lifecycle is closed'));
    }
    final intent = _sessionIntent ??= Object();
    return _enqueue((revision) => transition(revision, intent));
  }

  @override
  Future<CoreLifecycleResult> start() =>
      _requestRun((revision, _) => _start(revision));

  Future<CoreLifecycleResult> _start(int revision) async {
    if (_connected) {
      return CoreLifecycleResult(
        revision: revision,
        outcome: CoreLifecycleOutcome.coalesced,
      );
    }
    if (!_wantsSession) {
      return _superseded(revision);
    }
    final initializationError = await _service.init();
    if (initializationError.isNotEmpty) {
      throw StateError(initializationError);
    }
    if (!_wantsSession) {
      await _service.shutdown();
      return _superseded(revision);
    }
    try {
      _service.frames.connect();
    } catch (_) {
      await _service.shutdown();
      rethrow;
    }
    _connected = true;
    final String syncError;
    try {
      await globalState.container.read(vpnOptionsProvider.future);
      syncError = await _service.syncState(
        globalState.container.read(sharedStateProvider),
      );
    } catch (_) {
      await _disconnect();
      rethrow;
    }
    if (syncError.isNotEmpty) {
      await _disconnect();
      throw StateError(syncError);
    }
    if (!_wantsSession) {
      return _superseded(revision);
    }
    return CoreLifecycleResult(
      revision: revision,
      outcome: CoreLifecycleOutcome.applied,
    );
  }

  Future<void> _disconnect() async {
    _connected = false;
    _service.frames.disconnect();
    await _service.shutdown();
  }

  CoreLifecycleResult _superseded(int revision) => CoreLifecycleResult(
    revision: revision,
    outcome: CoreLifecycleOutcome.superseded,
  );

  @override
  int get lifecycleRevision => _lifecycleRevision;

  @override
  Future<CoreLifecycleResult> restart() =>
      _requestRun((revision, intent) async {
        await _stop(revision);
        if (!identical(_sessionIntent, intent)) {
          return _superseded(revision);
        }
        return _start(revision);
      });

  @override
  Future<CoreLifecycleResult> stop() {
    if (_closed) {
      return Future.error(StateError('Core lifecycle is closed'));
    }
    _sessionIntent = null;
    return _enqueue(_stop);
  }

  Future<CoreLifecycleResult> _stop(int revision) async {
    if (!_connected) {
      return CoreLifecycleResult(
        revision: revision,
        outcome: CoreLifecycleOutcome.coalesced,
      );
    }
    _connected = false;
    _service.frames.disconnect();
    final stopped = await _service.shutdown();
    if (!stopped) {
      throw StateError('Android Core service shutdown failed');
    }
    return CoreLifecycleResult(
      revision: revision,
      outcome: CoreLifecycleOutcome.applied,
    );
  }

  @override
  Future<CoreLifecycleResult> close() {
    return _closeOperation ??= _close();
  }

  Future<CoreLifecycleResult> _close() async {
    _sessionIntent = null;
    try {
      return await _enqueue(_stop);
    } finally {
      await _sessionEvents.cancel();
      await _crashController.close();
    }
  }

  // The service opens and closes the Core's listeners itself and reports a run
  // that ends, so the Core is not asked to.
  Future<ServiceRun?> sendServiceCommand(ServiceCommand command) =>
      _service.send(command);

  /// The number of the newest service command, so its stop report can be told apart.
  int get serviceCommandRevision => _service.commandRevision;
}

CoreLib? get coreLib => system.isAndroid ? CoreLib() : null;
