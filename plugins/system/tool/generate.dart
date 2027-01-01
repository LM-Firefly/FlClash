import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:pigeon/pigeon.dart';

const _package = 'com.follow.clash.system';
const _dart = 'lib/src/generated';
const _kotlin = 'android/src/main/kotlin/com/follow/clash/system/generated';
const _swift = 'ios/system/Sources/system/generated';

/// Each definition and the native sides Pigeon writes for it. HarmonyOS is not one of them: it is written by
/// hand against the same channels, which `test/ohos_channels_test.dart` compares.
const _definitions = [
  (name: 'android', native: {_kotlin}),
  (name: 'ios', native: {_swift}),
  (name: 'links', native: {_kotlin, _swift}),
  (name: 'ohos', native: <String>{}),
];

/// Run in the package's directory: `dart run tool/generate.dart [directory to write to]`.
Future<void> main(List<String> arguments) async {
  final root = arguments.firstOrNull ?? '.';
  for (final (:name, :native) in _definitions) {
    final title = '${name[0].toUpperCase()}${name.substring(1)}';
    final outputs = {
      for (final directory in [_dart, ...native])
        directory: p.join(root, directory),
    };
    for (final directory in outputs.values) {
      Directory(directory).createSync(recursive: true);
    }
    final dartOut = p.join(outputs[_dart]!, '$name.g.dart');
    final code = await Pigeon.runWithOptions(
      PigeonOptions(
        input: 'pigeons/$name.dart',
        dartPackageName: 'system',
        dartOut: dartOut,
        kotlinOut: _under(outputs[_kotlin], '$title.g.kt'),
        kotlinOptions: KotlinOptions(
          package: '$_package.generated',
          errorClassName: '${title}Error',
        ),
        swiftOut: _under(outputs[_swift], '$title.g.swift'),
        swiftOptions: SwiftOptions(errorClassName: '${title}Error'),
      ),
    );
    if (code != 0) {
      exitCode = code;
      return;
    }
    final format = await Process.run(Platform.resolvedExecutable, [
      'format',
      dartOut,
    ]);
    if (format.exitCode != 0) {
      stderr.write(format.stderr);
      exitCode = format.exitCode;
      return;
    }
  }
}

String? _under(String? directory, String name) =>
    directory == null ? null : p.join(directory, name);
