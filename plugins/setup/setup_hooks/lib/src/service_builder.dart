import 'dart:io';

import 'package:code_assets/code_assets.dart';
import 'package:path/path.dart' as p;

import 'artifact_set.dart';
import 'dist.dart';
import 'ohos.dart';
import 'path_remap.dart';
import 'target.dart';
import 'util.dart';

/// Where Cargo built a program, and what that build read.
typedef Built = ({String path, Set<Uri> inputs});

/// The host that goes on without the app.
Future<Built> buildHost({
  required String rootDir,
  required Target target,
  StreamedCommand cargo = runCommandStream,
  Map<String, String>? environment,
}) => _build(
  rootDir: rootDir,
  workspace: p.join(rootDir, 'services', 'host'),
  binary: hostName,
  target: target,
  // In a directory of its own it finds no runtime library beside it.
  rustflags: [if (target.os == OS.windows) '-Ctarget-feature=+crt-static'],
  cargo: cargo,
  environment: environment,
);

/// The command line, which asks the host.
Future<Built> buildCli({required String rootDir, required Target target}) =>
    _build(
      rootDir: rootDir,
      workspace: p.join(rootDir, 'services', 'cli'),
      binary: cliName,
      target: target,
      // As the host, it finds no runtime library beside it.
      rustflags: [if (target.os == OS.windows) '-Ctarget-feature=+crt-static'],
      cargo: runCommandStream,
      environment: null,
    );

/// The Helper pinned to [coreSha256].
Future<Built> buildHelper({
  required String rootDir,
  required String helperDir,
  required Target target,
  required String coreSha256,
  StreamedCommand cargo = runCommandStream,
  Map<String, String>? environment,
}) => _build(
  rootDir: rootDir,
  workspace: p.join(rootDir, helperDir),
  binary: 'helper',
  target: target,
  arguments: [
    if (target.os == OS.windows) ...['--features', 'windows-service'],
  ],
  told: {
    'CORE_SHA256': coreSha256,
    'CORE_NAME': '$coreName${target.executableExtension}',
  },
  cargo: cargo,
  environment: environment,
);

Future<Built> _build({
  required String rootDir,
  required String workspace,
  required String binary,
  required Target target,
  required StreamedCommand cargo,
  required Map<String, String>? environment,
  List<String> arguments = const [],
  List<String> rustflags = const [],
  Map<String, String> told = const {},
}) async {
  final triple = target.triple;
  await cargo(
    'cargo',
    [
      'build',
      '--locked',
      '--target',
      triple,
      '--release',
      '--bin',
      binary,
      ...arguments,
    ],
    workingDirectory: workspace,
    environment: {
      ...told,
      if (target.os == OS.macOS) ...{
        'SDKROOT': macosSdkRoot(),
        'MACOSX_DEPLOYMENT_TARGET': macosDeploymentTarget,
      },
      ...trimmedPathEnvironment(
        checkoutDir: rootDir,
        toolchainDir: workspace,
        targetTriple: triple,
        environment: environment,
        rustflags: rustflags,
      ),
    },
  );
  final built = p.join(
    cargoTargetDir(workspace, environment ?? Platform.environment),
    triple,
    'release',
    '$binary${target.executableExtension}',
  );
  return (
    path: built,
    inputs: cargoInputs(
      File(p.setExtension(built, '.d')).readAsStringSync(),
      workspace: Directory(workspace).resolveSymbolicLinksSync(),
    ),
  );
}
