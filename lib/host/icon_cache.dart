import 'dart:io';
import 'dart:typed_data';

import 'package:fl_clash/common/file.dart';
import 'package:fl_clash/common/path.dart';
import 'package:fl_clash/common/print.dart';
import 'package:path/path.dart';

import 'app_host.dart';
import 'generated/host_api.dart';

Stream<Uint8List> readIcon(String url) async* {
  final CachedIcon(:file, :stale) = await host.client.send(
    HostApi.iconsGet(url: url),
  );
  yield await File(file).readAsBytes();
  if (!stale) {
    return;
  }
  final String? newer;
  try {
    newer = await host.client.send(HostApi.iconsRefresh(url: url));
  } catch (_) {
    return;
  }
  if (newer != null) {
    yield await File(newer).readAsBytes();
  }
}

/// What the app kept icons in up to 0.9.7. Its index has the URL of each.
Future<void> deleteFormerIconCache() async {
  const name = 'libCachedImageData';
  try {
    await safeDeletePath(join(await appPath.tempDirPath, name));
    await for (final entry in Directory(await appPath.dataDirPath).list()) {
      if (basename(entry.path).startsWith('$name.')) {
        await entry.safeDelete();
      }
    }
  } catch (error) {
    commonPrint.log('The former icon cache stays: ${compactError(error)}');
  }
}
