import 'dart:io';

import 'package:fl_clash/common/release_asset.dart';
import 'package:path/path.dart' as p;

import 'steps.dart';

const _caBundle = 'concord/assets/ca-certificates.crt';

const _rustWorkspaces = ['concord', 'services/tunnel', 'plugins/bridge/rust'];

/// Fails before the build with everything it would stop for, one line each.
Future<void> checkRequirements(String root, ReleaseOs os) async {
  final missing = await switch (os) {
    ReleaseOs.ios => _iosMissing(root),
    ReleaseOs.ohos => _ohosMissing(root),
    _ => Future.value(const <String>[]),
  };
  if (missing.isEmpty) return;
  throw PackageError(
    'this machine is not set up to package ${os.name}:\n'
    '${missing.map((line) => '  - $line').join('\n')}',
  );
}

Future<List<String>> _iosMissing(String root) async {
  if (!Platform.isMacOS) return const ['a Mac: Xcode runs nowhere else'];
  final bundle = File(p.join(root, _caBundle));
  return [
    if (await _outputOf('xcodebuild', ['-version']) == null)
      'Xcode: install it, then name it with `sudo xcode-select -s`',
    if (!bundle.existsSync() || bundle.lengthSync() == 0)
      'root certificates in $_caBundle: run `make ca-bundle`; never commit it',
    ?await _rustTargetMissing(root, 'aarch64-apple-ios'),
  ];
}

Future<List<String>> _ohosMissing(String root) async {
  final flutter = Platform.environment['FLUTTER_OHOS'];
  final sdk = Platform.environment['HOS_SDK_HOME'];
  final native = p.join(sdk ?? '', 'default', 'openharmony', 'native');
  final tools = _harmonyToolsMissing(flutter);
  final java = _outputOf('java', ['-version']);
  final rust = _rustTargetMissing(root, 'aarch64-unknown-linux-ohos');
  return [
    if (sdk == null)
      'HOS_SDK_HOME: set it to the HarmonyOS SDK, the `sdk` directory of '
          "DevEco Studio's command line tools"
    else if (!Directory(native).existsSync())
      'HOS_SDK_HOME: it names $sdk, which has no default/openharmony/native',
    ?await tools,
    if (await java == null)
      'java: put a JDK on PATH, which hvigor packs the HAP with',
    ?await rust,
  ];
}

Future<String?> _harmonyToolsMissing(String? flutter) async {
  try {
    final doctor = await capture(flutter ?? 'flutter', ['doctor', '-v']);
    return harmonyToolsMissing(doctor, flutter: flutter);
  } on ProcessException catch (error) {
    return 'FLUTTER_OHOS: ${flutter ?? 'the flutter on PATH'} cannot be run: '
        '${error.message}';
  } on PackageError catch (error) {
    return 'FLUTTER_OHOS: $error';
  }
}

/// Flutter's HarmonyOS port looks for the tools where its build will.
String? harmonyToolsMissing(String doctor, {required String? flutter}) {
  final section = RegExp(
    r'^\[(.)\] HarmonyOS toolchain.*\n((?: .*\n?)*)',
    multiLine: true,
  ).firstMatch(doctor);
  if (section == null) {
    return 'FLUTTER_OHOS: set it to `bin/flutter` of the HarmonyOS port; '
        '${flutter ?? 'the flutter on PATH'} is not it';
  }
  if (const ['✓', '√'].contains(section[1])) return null;
  final problems = section[2]!.trimRight().split('\n').map((line) => '  $line');
  return 'the HarmonyOS tools, of which `flutter doctor -v` of the port says:\n'
      '${problems.join('\n')}';
}

Future<String?> _rustTargetMissing(String root, String target) async {
  final lacking = [
    for (final workspace in _rustWorkspaces)
      if (await _outputOf('rustup', [
            'target',
            'list',
            '--installed',
          ], workingDirectory: p.join(root, workspace))
          case final installed
          when installed == null || !installed.split('\n').contains(target))
        '$workspace/',
  ];
  return lacking.isEmpty
      ? null
      : 'the Rust target $target: run `rustup target add $target` in '
            '${lacking.join(', ')}';
}

/// Null when it cannot be run, or fails.
Future<String?> _outputOf(
  String executable,
  List<String> arguments, {
  String? workingDirectory,
}) async {
  try {
    return await capture(
      executable,
      arguments,
      workingDirectory: workingDirectory,
    );
  } on ProcessException {
    return null;
  } on PackageError {
    return null;
  }
}
