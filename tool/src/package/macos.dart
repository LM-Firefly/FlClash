import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/release_asset.dart';
import 'package:path/path.dart' as p;

import 'context.dart';
import 'steps.dart';

const macosProductsPath = 'build/macos/Build/Products/Release';
const macosHostPath =
    'Library/LoginItems/FlClashHost.app/Contents/MacOS/FlClashHost';
const macosCliPath = 'Helpers/flc';

String macosAppPath(PackageContext context) {
  final apps = Directory(
    context.path(macosProductsPath),
  ).listSync().where((entity) => entity.path.endsWith('.app')).toList();
  if (apps.length != 1) {
    throw PackageError(
      '$macosProductsPath holds ${apps.length} .app bundles, expected 1',
    );
  }
  return apps.single.path;
}

String macosSlice(ReleaseArch arch) =>
    arch == ReleaseArch.arm64 ? 'arm64' : 'x86_64';

Map<String, String> macosBuildEnvironment(ReleaseArch arch) => {
  'FLUTTER_XCODE_ARCHS': macosSlice(arch),
  'FLUTTER_MACOS_ARM64_ONLY': 'false',
};

void checkMacosSlice(String binary, String lipoArchs, String slice) {
  final found = lipoArchs.trim();
  if (found != slice) {
    throw PackageError('$binary is built for $found, not $slice');
  }
}

/// A global `flutter config` outranks [macosBuildEnvironment].
Task verifyMacosSlice(PackageContext context) {
  final slice = macosSlice(context.arch);
  return Task('check that the app and the programs in it are $slice', () async {
    final app = macosAppPath(context);
    final contents = p.join(app, 'Contents');
    for (final binary in [
      p.join(contents, 'MacOS', p.basenameWithoutExtension(app)),
      p.join(contents, 'MacOS', coreFileName),
      p.join(contents, macosHostPath),
      p.join(contents, macosCliPath),
    ]) {
      final result = await Process.run('lipo', ['-archs', binary]);
      if (result.exitCode != 0) {
        throw PackageError('lipo cannot read $binary: ${result.stderr}');
      }
      checkMacosSlice(binary, result.stdout as String, slice);
    }
  });
}

/// appdmg writes the window layout into `.DS_Store` itself, so packaging
/// never drives Finder.
TargetPlan planDmg(PackageContext context) {
  final config = context.makeConfig('dmg');
  final name = context.assetName(context.arch, 'dmg');
  final stage = context.stagingPath('dmg');
  final spec = p.join(stage, 'appdmg.json');
  final output = context.outputPath(name);

  return TargetPlan(
    steps: [
      Task(
        'copy the .app from $macosProductsPath into $stage and write $spec',
        () async {
          await recreateDirectory(stage);
          await Command('cp', ['-RH', macosAppPath(context), stage]).run();
          File(spec).writeAsStringSync(jsonEncode(config));
          final previous = File(output);
          if (previous.existsSync()) previous.deleteSync();
        },
      ),
      Command('appdmg', [spec, output]),
    ],
    artifacts: [PlannedArtifact(name: name, arch: context.arch)],
  );
}
