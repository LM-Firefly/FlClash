import 'dart:io';

import 'package:code_assets/code_assets.dart';
import 'package:flutter_rust_bridge_hooks/flutter_rust_bridge_hooks.dart';
import 'package:path/path.dart' as p;
import 'package:setup_hooks/setup_hooks.dart';

void main(List<String> args) async {
  await build(args, (input, output) async {
    if (skipsBuild(
      input: input,
      output: output,
      variable: skipBridgeVariable,
    )) {
      stdout.writeln('Skipping the Rust build: $skipBridgeVariable=1');
      return;
    }
    final environment = _trimmedPathEnvironment(input);
    final sdk = input.config.buildCodeAssets
        ? ohosSdk(input.config.code)
        : null;
    if (sdk != null) {
      await buildOhosLibrary(
        input: input,
        output: output,
        sdk: sdk,
        workspace: p.fromUri(input.packageRoot.resolve(_cratePath)),
        library: 'libbridge.so',
        name: 'src/rust/frb_generated.io.dart',
        fileName: 'libbridge.so',
        environment: environment,
      );
      return;
    }
    await FlutterRustBridgeNativeAssetsBuilder(
      cratePath: _cratePath,
      // Flutter links in every mode but debug, which is also what tests get.
      features: [if (!input.config.linkingEnabled) 'blocking'],
      extraCargoEnvironmentVariables: {
        ...environment,
        if (input.config.buildCodeAssets)
          ...androidBindgenEnvironment(input.config.code),
        if (input.config.buildCodeAssets &&
            input.config.code.targetOS == OS.iOS)
          'IPHONEOS_DEPLOYMENT_TARGET': iosDeploymentTarget,
        if (input.config.buildCodeAssets &&
            input.config.code.targetOS == OS.macOS)
          'MACOSX_DEPLOYMENT_TARGET': macosDeploymentTarget,
      },
    ).run(input: input, output: output);
  });
}

const _cratePath = 'rust';

Map<String, String> _trimmedPathEnvironment(BuildInput input) {
  if (!input.config.buildCodeAssets) return const {};
  return trimmedPathEnvironment(
    checkoutDir: Directory.fromUri(input.packageRoot.resolve('../..')).path,
    toolchainDir: Directory.fromUri(input.packageRoot.resolve(_cratePath)).path,
    targetTriple: rustTargetTriple(input.config.code),
  );
}
