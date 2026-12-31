import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:path/path.dart' show join;

import 'host.dart';
import 'snapshot_host.dart';

TunnelHost? tunnelHost;

/// Called by a platform that runs the Core in a VPN extension, before the app
/// first reads its directories or reaches the Core.
void useTunnelPlatform(TunnelPlatform platform) {
  tunnelHost = SnapshotTunnelHost(platform);
  AppPath.homeDirectory = () async =>
      Directory(join(await platform.sharedDirectory(), 'home'));
}
