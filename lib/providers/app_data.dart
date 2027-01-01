import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/tunnel/core_tunnel.dart';
import 'package:fl_clash/host/app_host.dart';
import 'package:fl_clash/host/host_channel.dart';
import 'package:fl_clash/host/service.dart';

/// The tunnel first, as nothing is to be lost when it does not stop. The host
/// comes last, and finishes at the next start what it has begun: what the app
/// kept of the settings would be taken over again if it were still there.
Future<void> clearAppData() async {
  await tunnelHost?.clear();
  if (!hasHost) await startHost(erases: true);
  await service?.leaveHost();
  // Before the erase, as a host that finishes one cut short would take it in.
  if (await service?.usageDirectory() case final kept?) {
    await safeDeletePath(kept);
  }
  if (!system.isDesktop) {
    await preferences.clearPreferences();
  }
  await host.erase();
}
