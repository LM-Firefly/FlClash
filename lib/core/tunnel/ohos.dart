import 'dart:ffi';

import 'package:fl_clash/core/api/channels/ffi_channel.dart';

import 'channel_platform.dart';
import 'offline_core.dart';

/// The native half is `TunnelPlugin.ets`.
final class OhosTunnelPlatform extends ChannelTunnelPlatform {
  const OhosTunnelPlatform();

  @override
  Future<ConcordLibrary> openOfflineCore() =>
      startOfflineLibrary(_openConcord, _startConcord);
}

DynamicLibrary _openConcord() => DynamicLibrary.open('libconcord.so');

int _startConcord(DynamicLibrary library) =>
    library.lookupFunction<Int32 Function(), int Function()>('concord_start')();
