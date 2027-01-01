import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:setup_hooks/src/error.dart';
import 'package:setup_hooks/src/ios_core.dart';
import 'package:test/test.dart';

void main() {
  late Directory root;
  late String output;
  late File roots;

  setUp(() {
    root = Directory.systemTemp.createTempSync('setup_ios_core_');
    roots = File(p.join(root.path, 'concord', 'assets', 'ca-certificates.crt'))
      ..createSync(recursive: true)
      ..writeAsStringSync('roots');
    Directory(
      p.join(root.path, 'services', 'tunnel'),
    ).createSync(recursive: true);
    output = p.join(root.path, 'ios', 'Libraries', 'libconcord_ios.a');
  });

  tearDown(() => root.deleteSync(recursive: true));

  Future<List<List<String>>> build(String platform, String contents) async {
    final ran = <List<String>>[];
    await buildIosCore(
      rootDir: root.path,
      platform: platform,
      output: output,
      run: (executable, arguments, {workingDirectory, environment}) async {
        ran.add([executable, ...arguments]);
        final isCore = arguments.contains('concord-ios');
        final workspace = isCore ? 'concord' : p.join('services', 'tunnel');
        expect(workingDirectory, p.join(root.path, workspace));
        if (isCore) {
          expect(environment, containsPair('CONCORD_PRODUCT_NAME', 'FlClash'));
        }
        expect(environment!['SDKROOT'], contains('MacOSX'));
        final triple = arguments[arguments.indexOf('--target') + 1];
        final built = File(
          p.join(
            Platform.environment['CARGO_TARGET_DIR'] ??
                p.join(root.path, workspace, 'target'),
            triple,
            'release',
            isCore ? 'libconcord_ios.a' : 'libtunnel.a',
          ),
        );
        final written = isCore ? contents : 'tunnel $contents';
        built.parent.createSync(recursive: true);
        if (!built.existsSync() || built.readAsStringSync() != written) {
          built.writeAsStringSync(written);
        }
      },
    );
    return ran;
  }

  test(
    'builds the Core and the tunnel for the phone and for the simulator',
    testOn: 'mac-os',
    () async {
      final tunnel = File(p.join(p.dirname(output), 'libtunnel.a'));
      for (final (platform, triple) in [
        ('iphoneos', 'aarch64-apple-ios'),
        ('iphonesimulator', 'aarch64-apple-ios-sim'),
      ]) {
        final ran = await build(platform, platform);
        expect(ran, everyElement(contains(triple)));
        expect(ran.last, containsAllInOrder(['--crate-type', 'staticlib']));
        expect(File(output).readAsStringSync(), platform);
        expect(tunnel.readAsStringSync(), 'tunnel $platform');
      }
    },
  );

  test(
    'leaves the library alone when Cargo built nothing',
    testOn: 'mac-os',
    () async {
      await build('iphoneos', 'one');
      final changed = FileStat.statSync(output).changed;

      await build('iphoneos', 'one');
      expect(FileStat.statSync(output).changed, changed);

      await build('iphoneos', 'two');
      expect(File(output).readAsStringSync(), 'two');
    },
  );

  test('builds no Core for the phone without root certificates', () async {
    final refused = throwsA(
      isA<BuildException>().having(
        (error) => error.message,
        'message',
        contains('make ca-bundle'),
      ),
    );
    roots.writeAsStringSync('');
    await expectLater(build('iphoneos', 'phone'), refused);
    roots.deleteSync();
    await expectLater(build('iphoneos', 'phone'), refused);
    expect(File(output).existsSync(), isFalse);
  });

  test('has no Core for another platform', () {
    expect(build('appletvos', ''), throwsA(isA<BuildException>()));
  });
}
