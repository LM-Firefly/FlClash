import 'dart:io';

import 'package:fl_clash/core/usage_spool.dart';
import 'package:path/path.dart' as p;

/// Reads what the extension keeps: one file for each batch, named by its id
/// and never written again once it has that name.
final class TunnelUsage implements UsageSpool {
  TunnelUsage({
    required Future<Directory> Function() directory,
    required Future<void> Function() take,
    required Future<void> Function() untilLastKept,
  }) : _directory = directory,
       _take = take,
       _untilLastKept = untilLastKept;

  static final _name = RegExp(r'^(\d+)\.json$');

  final Future<Directory> Function() _directory;
  final Future<void> Function() _take;

  final Future<void> Function() _untilLastKept;

  @override
  Future<String> usageDirectory() async => (await _directory()).path;

  @override
  Future<void> collectUsage() => _take();

  @override
  Future<List<String>> listUsage() async {
    await _untilLastKept();
    final directory = await _directory();
    if (!await directory.exists()) {
      return const [];
    }
    final ids = [
      await for (final entry in directory.list())
        if (_name.firstMatch(p.basename(entry.path)) case final match?)
          int.parse(match[1]!),
    ]..sort();
    return [for (final id in ids) '$id.json'];
  }
}
