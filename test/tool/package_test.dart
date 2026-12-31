import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart';
import 'package:fl_clash/common/release_asset.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../../tool/package.dart' as package;
import '../../tool/src/package/context.dart';
import '../../tool/src/package/ios.dart';
import '../../tool/src/package/macos.dart';
import '../../tool/src/package/manifest.dart';
import '../../tool/src/package/requirements.dart';
import '../../tool/src/package/steps.dart';
import '../../tool/src/package/tools.dart';
import '../../tool/src/package/version.dart';
import '../../tool/src/package/windows.dart';

PackageContext _context(
  ReleaseOs os, {
  ReleaseArch arch = ReleaseArch.amd64,
  String output = 'dist',
  String? root,
}) {
  return PackageContext(
    root: root ?? Directory.current.path,
    os: os,
    arch: arch,
    version: '0.9.4-pre.2',
    channel: 'pre',
    commit: '394f5bb82a524db3838aa441a8a348d038666ad7',
    installedVersion: '0.9.4+2026111612',
    description: 'A proxy client.',
    outputDirectory: output,
  );
}

void main() {
  test('parses -v, --env and several Android ABIs', () {
    final results = package.createPackageArgParser().parse([
      'android',
      '-v',
      '--env',
      'dev',
      '--arch',
      'arm64,universal',
    ]);

    expect(results['verbose'], isTrue);
    expect(results['env'], 'dev');
    expect(results['arch'], ['arm64', 'universal']);
    expect(results.rest, ['android']);
  });

  group('flutter build arguments', () {
    test('split the APK per ABI the run asks for', () {
      expect(
        package.flutterBuildArguments(
          _context(ReleaseOs.android),
          androidArches: [ReleaseArch.arm64, ReleaseArch.armv7],
          verbose: false,
        ),
        [
          'build',
          'apk',
          '--dart-define-from-file=env.json',
          '--split-per-abi',
          '--target-platform',
          'android-arm64,android-arm',
          '--build-name',
          '0.9.4',
          '--build-number',
          '2026111612',
        ],
      );
    });

    test('build a desktop bundle, verbose with -v', () {
      expect(
        package.flutterBuildArguments(
          _context(ReleaseOs.windows),
          verbose: true,
        ),
        [
          'build',
          'windows',
          '--dart-define-from-file=env.json',
          '--build-name',
          '0.9.4',
          '--build-number',
          '2026111612',
          '--verbose',
        ],
      );
    });
  });

  test('hands the build its tag only when it has one', () {
    expect(package.buildDefines(env: 'pre', tag: 'v0.9.4-pre.2+1'), {
      'APP_ENV': 'pre',
      'RELEASE_TAG': 'v0.9.4-pre.2+1',
    });
    expect(package.buildDefines(env: 'pre'), {'APP_ENV': 'pre'});
  });

  test('refuses to package while a skip variable is set', () {
    package.refuseSkipVariables(const {'PATH': '/bin'});
    for (final name in [
      'CARGO_FLCLASH_SKIP_CORE',
      'CARGO_FLCLASH_SKIP_BRIDGE',
    ]) {
      expect(
        () => package.refuseSkipVariables({name: '1'}),
        throwsA(
          isA<PackageError>().having(
            (error) => error.message,
            'message',
            contains(name),
          ),
        ),
      );
    }
  });

  test('packages every format of a platform by default', () {
    expect(package.defaultTargets, {
      ReleaseOs.android: ['apk'],
      ReleaseOs.ios: ['ipa'],
      ReleaseOs.linux: ['deb', 'appimage', 'rpm'],
      ReleaseOs.macos: ['dmg'],
      ReleaseOs.ohos: ['hap'],
      ReleaseOs.windows: ['exe', 'zip'],
    });
  });

  test('Linux and Windows build only the host arch outside a dry run', () {
    ReleaseArch arch(
      List<ReleaseArch> requested, {
      ReleaseOs os = ReleaseOs.linux,
      ReleaseArch? host = ReleaseArch.arm64,
      bool dryRun = false,
    }) => package.desktopArch(requested, os: os, host: host, dryRun: dryRun);

    expect(arch(const []), ReleaseArch.arm64);
    expect(
      arch(const [ReleaseArch.amd64], host: null, dryRun: true),
      ReleaseArch.amd64,
    );
    for (final os in [ReleaseOs.linux, ReleaseOs.windows]) {
      expect(
        () => arch(const [ReleaseArch.amd64], os: os),
        throwsA(isA<PackageError>()),
      );
    }
    expect(
      () => arch(const [ReleaseArch.armv7], dryRun: true),
      throwsA(isA<PackageError>()),
    );
  });

  test('a Mac builds the bundle for either arch', () {
    for (final (requested, slice) in [
      (ReleaseArch.amd64, 'x86_64'),
      (ReleaseArch.arm64, 'arm64'),
    ]) {
      final arch = package.desktopArch(
        [requested],
        os: ReleaseOs.macos,
        host: ReleaseArch.arm64,
        dryRun: false,
      );
      final steps = package.planBuild(
        _context(ReleaseOs.macos, arch: arch),
        env: 'pre',
        androidArches: const [],
        verbose: false,
      );

      expect(steps.whereType<Command>().single.environment, {
        'FLUTTER_XCODE_ARCHS': slice,
        'FLUTTER_MACOS_ARM64_ONLY': 'false',
      });
      expect(
        steps.map((step) => step.describe()),
        contains('# check that the app and the programs in it are $slice'),
      );
    }
  });

  test('refuses a macOS binary that is not exactly the packaged slice', () {
    checkMacosSlice('FlClashCore', 'x86_64\n', 'x86_64');
    for (final archs in ['arm64\n', 'x86_64 arm64\n']) {
      expect(
        () => checkMacosSlice('FlClashCore', archs, 'x86_64'),
        throwsA(isA<PackageError>()),
      );
    }
  });

  test('downloads the appimagetool build matching the host', () {
    expect(appImageToolArch(ReleaseArch.arm64), 'aarch64');
    expect(appImageToolArch(ReleaseArch.amd64), 'x86_64');
  });

  test('packages only a tag the release workflow publishes', () {
    for (final tag in ['v0.9.6', 'v0.9.6-pre.1', 'v0.9.6-pre.1+2']) {
      expect(checkReleaseTag(tag), tag);
    }
    for (final tag in [
      'v0.9.5-rs.1',
      'v0.9.5-rs.1+2',
      '0.9.6',
      'v0.9.6+1',
      'v0.9.6-beta',
    ]) {
      expect(() => checkReleaseTag(tag), throwsA(isA<PackageError>()));
    }
  });

  test('records the version of the tag it packages', () {
    final build = pubspecVersionOf('.').split('+').last;
    expect(installedVersionOf('.', tag: 'v99.1.2-pre.3+1'), '99.1.2+$build');
    expect(installedVersionOf('.'), pubspecVersionOf('.'));
  });

  test('plans every target under its release name', () {
    String names(ReleaseOs os, List<String> targets, {ReleaseArch? arch}) {
      final context = _context(os, arch: arch ?? ReleaseArch.amd64);
      return [
        for (final target in targets)
          ...package
              .planTarget(
                context,
                target,
                androidArches: const [
                  ReleaseArch.arm64,
                  ReleaseArch.armv7,
                  ReleaseArch.amd64,
                  ReleaseArch.universal,
                ],
              )
              .artifacts
              .map((artifact) => artifact.name),
      ].join(' ');
    }

    expect(
      names(ReleaseOs.windows, ['exe', 'zip'], arch: ReleaseArch.arm64),
      'FlClash-0.9.4-pre.2-windows-arm64-setup.exe '
      'FlClash-0.9.4-pre.2-windows-arm64-portable.zip',
    );
    expect(
      names(ReleaseOs.linux, ['deb', 'rpm', 'appimage']),
      'FlClash-0.9.4-pre.2-linux-amd64.deb '
      'FlClash-0.9.4-pre.2-linux-amd64.rpm '
      'FlClash-0.9.4-pre.2-linux-amd64.AppImage',
    );
    expect(
      names(ReleaseOs.macos, ['dmg'], arch: ReleaseArch.arm64),
      'FlClash-0.9.4-pre.2-macos-arm64.dmg',
    );
    expect(
      names(ReleaseOs.android, ['apk']),
      'FlClash-0.9.4-pre.2-android-arm64.apk '
      'FlClash-0.9.4-pre.2-android-armv7.apk '
      'FlClash-0.9.4-pre.2-android-amd64.apk '
      'FlClash-0.9.4-pre.2-android-universal.apk',
    );
    expect(
      names(ReleaseOs.ios, ['ipa'], arch: ReleaseArch.arm64),
      'FlClash-0.9.4-pre.2-ios-arm64.ipa',
    );
    expect(
      names(ReleaseOs.ohos, ['hap'], arch: ReleaseArch.arm64),
      'FlClash-0.9.4-pre.2-ohos-arm64.hap',
    );
    expect(() => names(ReleaseOs.macos, ['deb']), throwsA(isA<PackageError>()));
  });

  test('signs each program of the ipa with what the VPN needs', () {
    for (final source in iosEntitlements.values) {
      final entitlements = expandEntitlements(
        File(source).readAsStringSync(),
        appGroup: 'group.test',
      );

      expect(entitlements, contains('<string>group.test</string>'));
      expect(entitlements, contains('packet-tunnel-provider'));
    }
    expect(
      () => expandEntitlements(r'$(TEAM)', appGroup: 'group.test'),
      throwsA(isA<PackageError>()),
    );
  });

  test('tells the HarmonyOS port and the tools it lacks from its doctor', () {
    String doctor(String mark, String line) =>
        '[✓] Flutter (Channel stable)\n    • Engine\n\n'
        '[$mark] HarmonyOS toolchain - develop for HarmonyOS devices\n'
        '    $line\n\n[✗] Android toolchain\n    ✗ No Android SDK\n';

    expect(
      harmonyToolsMissing(doctor('✓', '• Ohpm version 6'), flutter: 'port'),
      isNull,
    );
    expect(
      harmonyToolsMissing(doctor('✗', '✗ Ohpm is missing'), flutter: 'port'),
      allOf(contains('Ohpm is missing'), isNot(contains('Android'))),
    );
    expect(
      harmonyToolsMissing('[✓] Flutter (Channel stable)\n', flutter: null),
      contains('FLUTTER_OHOS'),
    );
  });

  group('Inno Setup script', () {
    test('fills placeholders and leaves Inno constants alone', () {
      expect(
        renderInnoScript(
          'AppId={{APP_ID}}\nDefaultDirName={autopf64}\\{{APP_NAME}}\n'
          'Check: {{{param:x}',
          {'APP_ID': 'GUID', 'APP_NAME': 'FlClash'},
        ),
        'AppId=GUID\nDefaultDirName={autopf64}\\FlClash\nCheck: {{{param:x}',
      );
    });

    test('refuses a placeholder without a value or a template tag', () {
      expect(
        () => renderInnoScript('{{MISSING}}', const {}),
        throwsA(isA<PackageError>()),
      );
      expect(
        () => renderInnoScript('{% if x %}', const {}),
        throwsA(isA<PackageError>()),
      );
    });

    test('the template has a value for every placeholder', () {
      final context = _context(ReleaseOs.windows, arch: ReleaseArch.arm64);
      final config = context.makeConfig('exe');
      final template = File(
        'windows/packaging/exe/${config['script_template']}',
      ).readAsStringSync();
      final variables = innoVariables(
        context,
        config,
        sourceDir: 'stage',
        outputBaseName: 'out',
      );

      expect(variables['ARCH'], 'arm64');
      expect(variables['APP_VERSION'], '0.9.4+2026111612');
      expect(
        RegExp(r'\{\{([A-Z_]+)\}\}')
            .allMatches(template)
            .map((match) => match[1])
            .where((name) => !variables.containsKey(name)),
        isEmpty,
      );
    });
  });

  test('the Windows zip brings a portable folder without data', () async {
    final root = Directory.systemTemp.createTempSync('package_zip');
    addTearDown(() => root.deleteSync(recursive: true));
    final context = _context(
      ReleaseOs.windows,
      root: root.path,
      output: root.path,
    );
    for (final path in [
      p.join(windowsBundlePath(context), 'FlClash.exe'),
      p.join(windowsBundlePath(context), 'data', 'app.so'),
      context.path('windows/packaging/zip/README.txt'),
    ]) {
      File(path)
        ..createSync(recursive: true)
        ..writeAsStringSync(path);
    }

    final plan = planZip(context);
    for (final step in plan.steps) {
      await step.run();
    }

    final zip = File(context.outputPath(plan.artifacts.single.name));
    final entries = ZipDecoder().decodeBytes(zip.readAsBytesSync());
    expect(
      entries.where((entry) => entry.isFile).map((entry) => entry.name),
      unorderedEquals(['FlClash.exe', 'data/app.so', 'portable/README.txt']),
    );
  });

  group('manifest', () {
    late Directory temp;

    setUp(() => temp = Directory.systemTemp.createTempSync('package_test'));
    tearDown(() => temp.deleteSync(recursive: true));

    Future<ManifestEntry> artifact(
      String directory,
      ReleaseOs os,
      ReleaseArch arch,
      String extension, {
      String version = '0.9.4',
    }) {
      Directory(directory).createSync(recursive: true);
      final context = PackageContext(
        root: Directory.current.path,
        os: os,
        arch: arch,
        version: version,
        channel: 'stable',
        commit: 'c' * 40,
        installedVersion: '0.9.4+1',
        description: '',
        outputDirectory: directory,
      );
      final name = context.assetName(arch, extension);
      File(p.join(directory, name)).writeAsStringSync(name);
      return describeArtifact(context, PlannedArtifact(name: name, arch: arch));
    }

    test('records each artifact and writes the checksum file', () async {
      final dir = p.join(temp.path, 'linux');
      final entry = await artifact(
        dir,
        ReleaseOs.linux,
        ReleaseArch.amd64,
        'deb',
      );
      final checksums = writeManifest(dir, [entry]);

      expect(checksums, 'FlClash-0.9.4-SHA256SUMS');
      expect(
        File(p.join(dir, checksums)).readAsStringSync(),
        '${sha256.convert(utf8.encode(entry.name))}  ${entry.name}\n',
      );
      final json = jsonDecode(
        File(p.join(dir, manifestName)).readAsStringSync(),
      );
      expect(json['checksums'], checksums);
      expect(json['artifacts'], [
        {
          'name': 'FlClash-0.9.4-linux-amd64.deb',
          'sha256': entry.sha256,
          'size': entry.name.length,
          'version': '0.9.4',
          'channel': 'stable',
          'os': 'linux',
          'arch': 'amd64',
          'form': null,
          'commit': 'c' * 40,
        },
      ]);
    });

    test('merges the manifests of several runs into one', () async {
      final linux = p.join(temp.path, 'a');
      final macos = p.join(temp.path, 'b');
      final out = p.join(temp.path, 'dist');
      writeManifest(linux, [
        await artifact(linux, ReleaseOs.linux, ReleaseArch.amd64, 'deb'),
      ]);
      writeManifest(macos, [
        await artifact(macos, ReleaseOs.macos, ReleaseArch.arm64, 'dmg'),
      ]);

      final checksums = await mergeManifests([linux, macos], out);

      expect(readManifest(out).map((entry) => entry.name), [
        'FlClash-0.9.4-linux-amd64.deb',
        'FlClash-0.9.4-macos-arm64.dmg',
      ]);
      expect(
        File(
          p.join(out, checksums),
        ).readAsLinesSync().map((l) => l.split('  ').last),
        ['FlClash-0.9.4-linux-amd64.deb', 'FlClash-0.9.4-macos-arm64.dmg'],
      );
      expect(
        File(p.join(out, 'FlClash-0.9.4-macos-arm64.dmg')).existsSync(),
        isTrue,
      );
    });

    test('refuses a file that changed after its run', () async {
      final dir = p.join(temp.path, 'a');
      final entry = await artifact(
        dir,
        ReleaseOs.linux,
        ReleaseArch.amd64,
        'deb',
      );
      writeManifest(dir, [entry]);
      File(p.join(dir, entry.name)).writeAsStringSync('changed');

      expect(
        mergeManifests([dir], p.join(temp.path, 'dist')),
        throwsA(isA<PackageError>()),
      );
    });

    test('keeps one version per manifest', () async {
      final dir = p.join(temp.path, 'a');
      final deb = await artifact(
        dir,
        ReleaseOs.linux,
        ReleaseArch.amd64,
        'deb',
      );
      final rpm = await artifact(
        dir,
        ReleaseOs.linux,
        ReleaseArch.amd64,
        'rpm',
        version: '0.9.5',
      );

      expect(
        () => writeManifest(dir, [deb, rpm]),
        throwsA(isA<PackageError>()),
      );
    });
  });
}
