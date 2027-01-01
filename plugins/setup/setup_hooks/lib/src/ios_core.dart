import 'dart:io';

import 'package:code_assets/code_assets.dart';
import 'package:path/path.dart' as p;

import 'error.dart';
import 'options.dart';
import 'path_remap.dart';
import 'target.dart';
import 'util.dart';

/// The project's `IPHONEOS_DEPLOYMENT_TARGET`.
const iosDeploymentTarget = '15.0';

Future<void> buildIosCore({
  required String rootDir,
  required String platform,
  required String output,
  StreamedCommand run = runCommandStream,
}) async {
  final sdk = switch (platform) {
    'iphoneos' => IOSSdk.iPhoneOS,
    'iphonesimulator' => IOSSdk.iPhoneSimulator,
    _ => throw BuildException('No Core for $platform'),
  };
  final triple = rustTriple(OS.iOS, Architecture.arm64, iosSdk: sdk);
  final config = BuildConfig.load(rootDir: rootDir);
  final concord = p.join(rootDir, concordDir);
  if (sdk == IOSSdk.iPhoneOS) {
    _checkRoots(p.join(concord, 'assets', 'ca-certificates.crt'));
  }
  Future<void> build({
    required String workspace,
    required List<String> command,
    required String library,
    required String output,
    Map<String, String> environment = const {},
  }) async {
    await run(
      'cargo',
      command,
      workingDirectory: workspace,
      environment: {
        ...trimmedPathEnvironment(
          checkoutDir: rootDir,
          toolchainDir: workspace,
          targetTriple: triple,
        ),
        ...environment,
        'IPHONEOS_DEPLOYMENT_TARGET': iosDeploymentTarget,
        // Xcode's own is the phone's, which build scripts cannot link against.
        'SDKROOT': macosSdkRoot(),
      },
    );
    _copyBuilt(
      p.join(
        cargoTargetDir(workspace, Platform.environment),
        triple,
        'release',
        library,
      ),
      output,
    );
  }

  final release = ['--locked', '--release', '--target', triple];
  await build(
    workspace: concord,
    command: ['build', ...release, '-p', 'concord-ios'],
    library: 'libconcord_ios.a',
    output: output,
    environment: {'CONCORD_PRODUCT_NAME': config.productName},
  );
  // The extension's own library goes beside the Core.
  await build(
    workspace: p.join(rootDir, 'services', 'tunnel'),
    command: ['rustc', ...release, '--lib', '--crate-type', 'staticlib'],
    library: 'libtunnel.a',
    output: p.join(p.dirname(output), 'libtunnel.a'),
  );
}

void _copyBuilt(String from, String to) {
  final built = File(from);
  final library = File(to);
  if (_isCopy(built, library)) {
    return;
  }
  ensureDir(library.parent.path);
  built.copySync(to);
  library.setLastModifiedSync(built.lastModifiedSync());
}

// Xcode links again whenever a library's time changes.
bool _isCopy(File built, File copy) =>
    copy.existsSync() && copy.lastModifiedSync() == built.lastModifiedSync();

/// iOS lets no app read its roots, so without these the Core trusts no server.
void _checkRoots(String path) {
  final bundle = File(path);
  if (!bundle.existsSync() || bundle.lengthSync() == 0) {
    throw BuildException(
      'The Core for an iPhone has no root certificates: $path is empty. '
      'Run `make ca-bundle` in the repository.',
    );
  }
}
