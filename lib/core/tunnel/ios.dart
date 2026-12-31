import 'dart:ffi';

import 'package:ffi/ffi.dart';
import 'package:fl_clash/core/api/channels/ffi_channel.dart';

import 'channel_platform.dart';
import 'offline_core.dart';

/// The app's side of the Packet Tunnel extension; the native half is
/// `TunnelPlugin.swift`.
final class IosTunnelPlatform extends ChannelTunnelPlatform {
  const IosTunnelPlatform();

  @override
  bool get systemJudges => true;

  @override
  Future<ConcordLibrary> openOfflineCore() =>
      startOfflineLibrary(_openConcord, _startConcord);
}

DynamicLibrary _openConcord() =>
    DynamicLibrary.open('Concord.framework/Concord');

final class _ConcordIosOptions extends Struct {
  @Uint32()
  external int workerThreads;

  @Uint64()
  external int memoryLimit;

  @Uint64()
  external int memorySafetyMargin;
}

/// The Core's own limit is the extension's, which the app is over from the start.
const _appMemoryLimit = 1 << 30;

int _startConcord(DynamicLibrary library) => using((arena) {
  final options = arena<_ConcordIosOptions>();
  options.ref.memoryLimit = _appMemoryLimit;
  return library.lookupFunction<
    Int32 Function(Pointer<_ConcordIosOptions>),
    int Function(Pointer<_ConcordIosOptions>)
  >('concord_start')(options);
});
