import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/api/core_api.dart';
import 'package:fl_clash/core/api/rpc_core_api.dart';
import 'package:fl_clash/core/backend.dart';
import 'package:fl_clash/core/tunnel/core_tunnel.dart';
import 'package:fl_clash/host/service.dart';

import 'app_host.dart';
import 'host_channel.dart';

final class HostedCore implements CoreBackend {
  @override
  final CoreHosting hosting = switch (system.hostKind) {
    HostKind.android => AndroidServiceHosting(service!),
    HostKind.desktop => const ChildProcessHosting(),
    HostKind.tunnelExtension => TunnelHosting(
      tunnelHost ?? unsupportedOnHost('The Core'),
    ),
  };

  @override
  late final CoreApi api = RpcCoreApi(host.client);

  /// Leaves a Core that the system runs, which outlives the app, as does the
  /// host the Android service follows.
  @override
  Future<void> close() => releaseHost();
}
