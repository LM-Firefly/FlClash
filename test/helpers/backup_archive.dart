import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';

Future<String> writeBackup(String path, Map<String, List<int>> files) async {
  final encoder = ZipFileEncoder()..create(path);
  for (final MapEntry(key: name, value: bytes) in files.entries) {
    encoder.addArchiveFile(ArchiveFile.bytes(name, bytes));
  }
  await encoder.close();
  return path;
}

Future<String> writeBackupOf(
  String path, {
  required Object? config,
  String? database,
  Map<String, String> files = const {},
}) => writeBackup(path, {
  'config.json': utf8.encode(json.encode(config)),
  if (database != null) 'database.sqlite': File(database).readAsBytesSync(),
  for (final MapEntry(key: name, value: text) in files.entries)
    name: utf8.encode(text),
});
