import 'dart:io';

import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';
import 'package:path/path.dart' as p;
import 'package:setup_hooks/src/error.dart';
import 'package:setup_hooks/src/ohos.dart';
import 'package:setup_hooks/src/target.dart';
import 'package:test/test.dart';

void main() {
  late Directory directory;
  late String sdk;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('setup_ohos_');
    sdk = p.join(directory.path, 'openharmony', 'native');
    File(
      p.join(sdk, 'build', 'cmake', 'ohos.toolchain.cmake'),
    ).createSync(recursive: true);
  });

  tearDown(() => directory.deleteSync(recursive: true));

  CodeConfig code({
    String? compiler,
    OS os = OS.linux,
    Architecture architecture = Architecture.arm64,
  }) {
    final builder = BuildInputBuilder()
      ..setupShared(
        packageRoot: directory.uri,
        packageName: 'setup',
        outputDirectoryShared: directory.uri,
        outputFile: directory.uri.resolve('output.json'),
      )
      ..setupBuildInput()
      ..config.setupBuild(linkingEnabled: false);
    CodeAssetExtension(
      targetArchitecture: architecture,
      targetOS: os,
      linkModePreference: LinkModePreference.dynamic,
      cCompiler: compiler == null
          ? null
          : CCompilerConfig(
              compiler: Uri.file(compiler),
              archiver: Uri.file('/bin/ar'),
              linker: Uri.file('/bin/ld'),
            ),
      android: os == OS.android ? AndroidCodeConfig(targetNdkApi: 23) : null,
    ).setupBuildInput(builder);
    return builder.build().config.code;
  }

  test('only the compiler of a HarmonyOS SDK makes a Linux target ohos', () {
    final ohos = code(compiler: p.join(sdk, 'llvm', 'bin', 'clang'));

    expect(ohosSdk(ohos), sdk);
    expect(rustTargetTriple(ohos), 'aarch64-unknown-linux-ohos');
    for (final compiler in [
      null,
      '/usr/bin/clang',
      '/usr/lib/llvm/bin/clang',
    ]) {
      final linux = code(compiler: compiler);
      expect(ohosSdk(linux), isNull);
      expect(rustTargetTriple(linux), 'aarch64-unknown-linux-gnu');
    }
    final android = code(
      compiler: p.join(sdk, 'llvm', 'bin', 'clang'),
      os: OS.android,
    );
    expect(rustTargetTriple(android), 'aarch64-linux-android');
  });

  test('rejects the architectures no phone has', () {
    expect(
      () => ohosSdk(
        code(
          compiler: p.join(sdk, 'llvm', 'bin', 'clang'),
          architecture: Architecture.x64,
        ),
      ),
      throwsA(isA<BuildException>()),
    );
  });

  test('the inputs are what Cargo lists, inside directories too, and the '
      'manifests it leaves out', () {
    final root = Directory.systemTemp.createTempSync('ohos inputs');
    addTearDown(() => root.deleteSync(recursive: true));
    final workspace = p.join(root.path, 'workspace');
    String file(String name) {
      final file = File(p.join(root.path, name))..createSync(recursive: true);
      return file.path;
    }

    final source = file('workspace/crates/a/src/lib.rs');
    final outside = file('registry/b/src/lib.rs');
    file('registry/b/Cargo.toml');
    final watched = p.join(workspace, 'crates', 'a', 'go');
    final expected = {
      for (final path in [
        source,
        outside,
        file('workspace/crates/a/go/main.go'),
        file('workspace/crates/a/go/sub/sub.go'),
        file('workspace/crates/a/Cargo.toml'),
        file('workspace/Cargo.toml'),
        file('workspace/Cargo.lock'),
      ])
        Uri.file(path),
      Uri.directory(watched),
      Uri.directory(p.join(watched, 'sub')),
    };
    final listed = [
      source,
      outside,
      watched,
    ].map((path) => path.replaceAll(' ', r'\ ')).join(' ');

    expect(
      cargoInputs('/out/lib.so: $listed\n\n$source:\n', workspace: workspace),
      expected,
    );
  });
}
