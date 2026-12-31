import 'dart:io';

import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';

/// `CARGO_`, as hooks_runner hands a hook only the variables on its own list.
const skipCoreVariable = 'CARGO_FLCLASH_SKIP_CORE';
const skipBridgeVariable = 'CARGO_FLCLASH_SKIP_BRIDGE';

bool skipsBuild({
  required BuildInput input,
  required BuildOutputBuilder output,
  required String variable,
}) {
  if (Platform.environment[variable] != '1') return false;
  if (input.config.buildCodeAssets &&
      input.config.code.targetOS != OS.current) {
    throw BuildError(
      message:
          '$variable=1 is for tests on this machine; unset it to build for '
          '${input.config.code.targetOS}',
    );
  }
  final neverUpToDateForFlutter = input.packageRoot.resolve('hook/');
  output.dependencies.add(neverUpToDateForFlutter);
  return true;
}
