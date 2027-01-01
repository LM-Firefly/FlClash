import 'dart:async';

import 'package:fl_clash/core/api/channels/ffi_channel.dart';
import 'package:fl_clash/host/app_host.dart';
import 'package:fl_clash/host/host_channel.dart';
import 'package:fl_clash/host/run.dart';

/// The Core in this process, which the host reaches through its library.
interface class CoreHere {
  final Future<ConcordLibrary> Function() _open;
  final void Function() _onLost;
  Future<void>? _attached;

  CoreHere(this._open, {required void Function() onLost}) : _onLost = onLost;

  /// Not kept once it failed or the session ended, so the next call starts over.
  Future<void> attach() => _attached ??= _attach().onError((error, stackTrace) {
    _attached = null;
    Error.throwWithStackTrace(error!, stackTrace);
  });

  Future<void> restart() =>
      _attached == null ? attach() : host.client.applyConfig(force: true);

  Future<void> _attach() async {
    final functions = await _open();
    final attached = Completer<void>();
    var served = false;
    void fail(Object error, [StackTrace? stackTrace]) {
      if (!attached.isCompleted) {
        attached.completeError(error, stackTrace);
      }
    }

    attachCore(functions).listen(
      (_) {
        served = true;
        attached.complete();
      },
      onError: fail,
      onDone: () {
        fail(StateError('The Core ended the session'));
        if (served) {
          _attached = null;
          _onLost();
        }
      },
    );
    return attached.future;
  }
}
