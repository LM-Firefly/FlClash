import 'dart:io';

import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';
import 'package:path/path.dart' as p;

import 'error.dart';
import 'util.dart';

const ohosTriple = 'aarch64-unknown-linux-ohos';

/// The `native` directory of the SDK a HarmonyOS build compiles with. Flutter's
/// HarmonyOS port calls its target Linux, so only the compiler tells them apart.
String? ohosSdk(CodeConfig code) {
  final compiler = code.cCompiler?.compiler;
  if (code.targetOS != OS.linux || compiler == null) return null;
  final sdk = p.normalize(p.join(p.fromUri(compiler), '..', '..', '..'));
  if (!File(_cmakeToolchain(sdk)).existsSync()) return null;
  if (code.targetArchitecture != Architecture.arm64) {
    throw BuildException(
      'No HarmonyOS build for ${code.targetArchitecture}, only for arm64',
    );
  }
  return sdk;
}

String _cmakeToolchain(String sdk) =>
    p.join(sdk, 'build', 'cmake', 'ohos.toolchain.cmake');

Map<String, String> ohosEnvironment(String sdk) {
  final bin = p.join(sdk, 'llvm', 'bin');
  final clang = p.join(bin, 'aarch64-unknown-linux-ohos-clang');
  final target = ohosTriple.replaceAll('-', '_');
  return {
    'CC_$target': clang,
    'CXX_$target': '$clang++',
    'AR_$target': p.join(bin, 'llvm-ar'),
    'CARGO_TARGET_${target.toUpperCase()}_LINKER': clang,
    'CMAKE_TOOLCHAIN_FILE_$target': _cmakeToolchain(sdk),
    'LIBCLANG_PATH': p.join(sdk, 'llvm', 'lib'),
    'BINDGEN_EXTRA_CLANG_ARGS_$target':
        '--target=aarch64-linux-ohos --sysroot=${p.join(sdk, 'sysroot')} '
        '-D__MUSL__',
    'BORING_BSSL_RUST_CPPLIB': 'c++_static',
  };
}

Future<void> buildOhosLibrary({
  required BuildInput input,
  required BuildOutputBuilder output,
  required String sdk,
  required String workspace,
  required String library,
  required String name,
  required String fileName,
  String cargoCommand = 'build',
  List<String> cargoArguments = const [],
  Map<String, String> environment = const {},
  StreamedCommand run = runCommandStream,
}) async {
  final target = p.join(p.fromUri(input.outputDirectoryShared), 'target');
  await run(
    'cargo',
    [
      cargoCommand,
      '--locked',
      '--release',
      '--target',
      ohosTriple,
      '--target-dir',
      target,
      ...cargoArguments,
    ],
    workingDirectory: workspace,
    environment: {...ohosEnvironment(sdk), ...environment},
  );
  final built = p.join(target, ohosTriple, 'release', library);
  final packaged = p.join(p.fromUri(input.outputDirectory), fileName);
  File(built).copySync(packaged);
  output.assets.code.add(
    CodeAsset(
      package: input.packageName,
      name: name,
      linkMode: DynamicLoadingBundled(),
      file: Uri.file(packaged),
    ),
  );
  output.dependencies.addAll(
    cargoInputs(
      File(p.setExtension(built, '.d')).readAsStringSync(),
      workspace: Directory(workspace).resolveSymbolicLinksSync(),
    ),
  );
}

/// What a Cargo `.d` file lists, which can be a directory a build script
/// watches, and the manifests of [workspace], which Cargo leaves out.
Set<Uri> cargoInputs(String depInfo, {required String workspace}) {
  final listed = depInfo
      .split('\n')
      .where((line) => line.contains(': '))
      .expand(
        (line) => line.substring(line.indexOf(': ') + 2).split(_separator),
      )
      .where((path) => path.isNotEmpty)
      .map((path) => path.replaceAll(r'\ ', ' '))
      .toSet();
  final manifests = {
    for (final name in [
      'Cargo.lock',
      'rust-toolchain.toml',
      '.cargo/config.toml',
    ])
      p.join(workspace, name),
    for (final path in listed)
      for (
        var directory = p.dirname(path);
        directory == workspace || p.isWithin(workspace, directory);
        directory = p.dirname(directory)
      )
        p.join(directory, 'Cargo.toml'),
  };
  return {
    for (final path in listed)
      if (Directory(path) case final directory when directory.existsSync()) ...[
        directory.uri,
        for (final entry in directory.listSync(recursive: true)) entry.uri,
      ] else
        Uri.file(path),
    for (final path in manifests)
      if (File(path).existsSync()) Uri.file(path),
  };
}

final _separator = RegExp(r'(?<!\\)\s+');
