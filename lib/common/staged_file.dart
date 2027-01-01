import 'dart:io';

import 'package:fl_clash/common/constant.dart';
import 'package:fl_clash/common/file.dart';
import 'package:fl_clash/common/path.dart';
import 'package:path/path.dart';

/// How a command names what the app wrote to `temp/` for the host to take.
String stagedName(String path) => '$coreTempDirectoryName/${basename(path)}';

Future<T> withStagedFile<T>(
  List<int> bytes,
  Future<T> Function(String file) use,
) async {
  final file = File(await appPath.coreTempFilePath);
  try {
    await file.safeWriteAsBytes(bytes);
    return await use(stagedName(file.path));
  } finally {
    await file.safeDelete();
  }
}
