import 'dart:io';

import 'package:code_assets/code_assets.dart';
import 'package:path/path.dart' as p;
import 'package:setup_hooks/src/service_builder.dart';
import 'package:setup_hooks/src/target.dart';
import 'package:test/test.dart';

void main() {
  late Directory root;
  late String inherited;
  const target = Target(OS.linux, Architecture.x64);

  setUp(() {
    root = Directory.systemTemp.createTempSync('setup_cargo_target_');
    root = Directory(root.resolveSymbolicLinksSync());
    inherited = p.join(root.path, 'elsewhere');
  });

  tearDown(() => root.deleteSync(recursive: true));

  test(
    'the Helper comes from where Cargo built it, told the Core it pins',
    () async {
      final helperDir = Directory(p.join(root.path, 'services', 'helper'))
        ..createSync(recursive: true);
      final source = p.join(helperDir.path, 'src', 'main.rs');
      Map<String, String>? seen;

      final helper = await buildHelper(
        rootDir: root.path,
        helperDir: 'services/helper',
        target: target,
        coreSha256: 'core-sha256',
        environment: {'CARGO_TARGET_DIR': inherited},
        cargo: (executable, arguments, {workingDirectory, environment}) async {
          seen = environment;
          final built = p.join(inherited, target.triple, 'release');
          File(p.join(built, 'helper.d'))
            ..createSync(recursive: true)
            ..writeAsStringSync('helper: $source\n');
        },
      );

      expect(
        helper.path,
        p.join(inherited, target.triple, 'release', 'helper'),
      );
      expect(helper.inputs, [Uri.file(source)]);
      expect(seen?['CORE_SHA256'], 'core-sha256');
    },
  );

  test('the host comes from where Cargo built it, with what it read', () async {
    const windows = Target(OS.windows, Architecture.arm64);
    final workspace = Directory(p.join(root.path, 'services', 'host'))
      ..createSync(recursive: true);
    final manifest = File(p.join(workspace.path, 'Cargo.toml'))..createSync();
    final source = p.join(workspace.path, 'src', 'main.rs');
    Map<String, String>? seen;

    final host = await buildHost(
      rootDir: root.path,
      target: windows,
      environment: {'CARGO_TARGET_DIR': inherited},
      cargo: (executable, arguments, {workingDirectory, environment}) async {
        seen = environment;
        final built = p.join(inherited, windows.triple, 'release');
        File(p.join(built, 'FlClashHost.d'))
          ..createSync(recursive: true)
          ..writeAsStringSync('FlClashHost.exe: $source\n');
      },
    );

    expect(
      host.path,
      p.join(inherited, windows.triple, 'release', 'FlClashHost.exe'),
    );
    expect(host.inputs, [Uri.file(source), manifest.uri]);
    expect(seen?.values, contains(contains('+crt-static')));
  });
}
