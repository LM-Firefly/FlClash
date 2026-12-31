import 'dart:async';

import 'package:fl_clash/common/system.dart';
import 'package:fl_clash/host/app_host.dart';
import 'package:fl_clash/host/run.dart';
import 'package:fl_clash/providers/on_demand.dart';
import 'package:fl_clash/providers/run.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class NetworkManager extends ConsumerStatefulWidget {
  final void Function(NetworkState state) onNetworkChanged;
  final Widget child;

  const NetworkManager({
    super.key,
    required this.onNetworkChanged,
    required this.child,
  });

  @override
  ConsumerState<NetworkManager> createState() => _NetworkManagerState();
}

class _NetworkManagerState extends ConsumerState<NetworkManager> {
  @override
  void initState() {
    super.initState();
    // What it changes cannot change while the widgets are being built.
    scheduleMicrotask(() {
      if (mounted) {
        ref.listenManual(
          networkProvider,
          (_, report) => _tell(report),
          fireImmediately: true,
        );
      }
    });
    if (system.isDesktop) {
      ref.listenManual(
        locationPermissionsProvider.select(
          (permission) => permission == WifiSsidPermission.granted,
        ),
        (_, _) => unawaited(
          globalState.safeRun(() => host.client.wifiPermissionChanged()),
        ),
      );
    }
  }

  void _tell(NetworkReport? report) {
    if (report != null) {
      widget.onNetworkChanged((wifi: report.wifi, vpn: report.vpn));
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
