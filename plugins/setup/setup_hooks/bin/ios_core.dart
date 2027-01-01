import 'dart:io';

import 'package:setup_hooks/src/error.dart';
import 'package:setup_hooks/src/ios_core.dart';
import 'package:setup_hooks/src/logging.dart';

/// Run by the Xcode project's `Build Core` phase, with the repository, the
/// platform and the Core's output.
Future<void> main(List<String> args) async {
  final [rootDir, platform, output] = args;
  initLogging(logFile: hookLogPath(rootDir));
  try {
    await buildIosCore(rootDir: rootDir, platform: platform, output: output);
  } on BuildException catch (error) {
    stderr.writeln('error: ${error.message}');
    exitCode = 1;
  } on CommandFailedException catch (error) {
    stderr.writeln('error: $error');
    exitCode = 1;
  } finally {
    closeLogging();
  }
}
