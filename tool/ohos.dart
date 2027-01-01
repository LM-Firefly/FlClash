import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'src/ohos/signing.dart';
import 'src/ohos/tree.dart';
import 'src/package/steps.dart';

const _usage = '''
Builds for HarmonyOS in a copy of the checkout under build/ohos, because
Flutter's HarmonyOS port needs plugin forks that must not reach the other
platforms.

usage: dart tool/ohos.dart [flutter arguments | sign | install]

Without arguments the Dart code and the native libraries are compiled for arm64
and checked, which needs no DevEco Studio and no signing. With them, for example
`build hap --release`, that Flutter command runs in the tree instead.

`sign` builds the HAP and signs it; `install` then also puts it over the one on
a phone. Both read ohos/signing.local.json, of strings: bundleName, certificate
(.cer), profile (.p7b), keystore (.p12), keyAlias, passwordFile and, to install,
device (from `hdc list targets`). Paths are from ohos/ or absolute.

Only tracked files are copied, in their working tree state. The copy takes your
own bundle name from ohos/signing.local.json: {"bundleName": "..."}

  FLUTTER_OHOS  flutter of the HarmonyOS port (default: flutter on PATH)
  HOS_SDK_HOME  the HarmonyOS SDK, as the port expects it''';

const _output = 'build/ohos-out';

Future<void> main(List<String> arguments) async {
  if (arguments.contains('--help') || arguments.contains('-h')) {
    stdout.writeln(_usage);
    return;
  }
  try {
    if (arguments case ['sign'] || ['install']) {
      await _signed(install: arguments.first == 'install');
    } else {
      await _build(arguments);
    }
  } on OhosBuildException catch (error) {
    stderr.writeln(error);
    exitCode = 1;
  }
}

Future<void> _signed({required bool install}) async {
  final checkout = Directory.current.path;
  final settings = signingSettings(checkout, install: install);
  final password = File(
    p.join(checkout, 'ohos', settings['passwordFile']),
  ).readAsStringSync().trim();
  await _build(const ['build', 'hap', '--release', '--no-codesign']);

  final toolchains = p.join(p.dirname(_nativeSdk()), 'toolchains');
  final javaHome = Platform.environment['JAVA_HOME'];
  final java = javaHome == null ? 'java' : p.join(javaHome, 'bin', 'java');
  final signTool = p.join(toolchains, 'lib', 'hap-sign-tool.jar');
  final outputs = p.join(checkout, hapOutputs);
  final signed = File(p.join(outputs, 'entry-default-signed.hap'));
  if (signed.existsSync()) signed.deleteSync();

  await _masked(java, [
    '-jar',
    signTool,
    ...signArguments(
      checkout,
      settings,
      password: password,
      input: p.join(checkout, unsignedHapPath),
      output: signed.path,
    ),
  ], password);
  await _masked(java, [
    ...['-jar', signTool, 'verify-app', '-inFile', signed.path],
    ...['-outCertChain', p.join(outputs, 'signed.chain.cer')],
    ...['-outProfile', p.join(outputs, 'signed.profile.p7b')],
  ], password);
  stdout.writeln('Signed ${signed.path}');
  if (!install) return;

  final answer = await _masked(
    p.join(toolchains, 'hdc'),
    installArguments(settings['device']!, signed.path),
    password,
  );
  // hdc exits with 0 whether or not the phone took it.
  if (!answer.contains('successfully')) {
    throw const OhosBuildException('The phone did not install the app');
  }
}

/// Runs without echoing the command line, which holds the password.
Future<String> _masked(
  String executable,
  List<String> arguments,
  String secret,
) async {
  final result = await Process.run(executable, arguments);
  final output = masked('${result.stdout}${result.stderr}', secret);
  stdout.write(output);
  if (result.exitCode != 0) {
    throw OhosBuildException(
      '${p.basename(executable)} exited with ${result.exitCode}',
    );
  }
  return output;
}

Future<void> _build(List<String> arguments) async {
  final checkout = Directory.current.path;
  final tree = p.join(checkout, ohosTreePath);
  final sdk = _nativeSdk();
  syncTree(
    checkout: checkout,
    tree: tree,
    files: _trackedFiles(),
    patches: [sqlitePatch, ?bundlePatch(checkout)],
  );
  final flutter = Platform.environment['FLUTTER_OHOS'] ?? 'flutter';
  for (final command in [
    ['pub', 'get'],
    if (arguments.isEmpty)
      const [
        'assemble',
        '--no-version-check',
        '--output=$_output',
        '-dTargetPlatform=ohos-arm64',
        '-dOhosArchs=ohos-arm64',
        '-dBuildMode=release',
        '-dTargetFile=lib/main.dart',
        '-dTreeShakeIcons=false',
        'ohos_aot_bundle_release_ohos-arm64',
      ]
    else
      arguments,
  ]) {
    await Command(flutter, command, workingDirectory: tree).run();
  }
  if (arguments.isNotEmpty && arguments.first != 'build') return;
  _checkPlugins(tree);
  _checkLibraries(
    Directory(
      arguments.isEmpty
          ? p.join(tree, _output)
          : p.join(tree, 'ohos', 'entry', 'libs'),
    ),
    dartCode: arguments.isEmpty ? 'app.so' : 'libapp.so',
    readelf: p.join(sdk, 'llvm', 'bin', 'llvm-readelf'),
  );
}

void _checkPlugins(String tree) {
  final missing = unregistered(
    File(p.join(tree, 'pubspec_overrides.yaml')).readAsStringSync(),
    File(
      p.join(
        tree,
        '.dart_tool',
        'flutter_build',
        'dart_plugin_registrant.dart',
      ),
    ).readAsStringSync(),
  );
  if (missing.isNotEmpty) {
    throw OhosBuildException('No Dart side registered: ${missing.join(', ')}');
  }
}

String _nativeSdk() {
  final home = Platform.environment['HOS_SDK_HOME'];
  final sdk = home == null
      ? null
      : p.join(home, 'default', 'openharmony', 'native');
  if (sdk == null || !Directory(sdk).existsSync()) {
    throw OhosBuildException(
      'HOS_SDK_HOME must name the HarmonyOS SDK; ${sdk ?? 'it'} is missing',
    );
  }
  return sdk;
}

List<String> _trackedFiles() {
  final result = Process.runSync('git', [
    'ls-files',
    '--recurse-submodules',
    '-z',
  ], stdoutEncoding: utf8);
  if (result.exitCode != 0) {
    throw OhosBuildException('git ls-files failed: ${result.stderr}');
  }
  return [
    for (final file in (result.stdout as String).split('\x00'))
      if (file.isNotEmpty) file,
  ];
}

void _checkLibraries(
  Directory directory, {
  required String dartCode,
  required String readelf,
}) {
  final libraries = [
    if (directory.existsSync())
      for (final file in directory.listSync(recursive: true).whereType<File>())
        if (file.path.endsWith('.so')) file,
  ];
  final problems = [
    for (final library in libraries)
      if (_problemOf(library, readelf) case final problem?)
        '${p.relative(library.path, from: directory.path)}: $problem',
    for (final name in [
      dartCode,
      'libconcord.so',
      'libbridge.so',
      'libtunnel.so',
    ])
      if (!libraries.any((library) => p.basename(library.path) == name))
        '$name was not built',
  ];
  if (problems.isNotEmpty) {
    throw OhosBuildException(problems.join('\n'));
  }
  stdout.writeln('Checked ${libraries.length} libraries');
}

String? _problemOf(File library, String readelf) {
  final result = Process.runSync(readelf, [
    '--file-header',
    '--dynamic-table',
    library.path,
  ]);
  return result.exitCode == 0
      ? libraryProblem(result.stdout as String)
      : 'unreadable: ${result.stderr}';
}
