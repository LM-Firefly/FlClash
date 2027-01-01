import 'dart:io';

import 'package:fl_clash/common/release_asset.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import '../../tool/src/package/linux.dart';
import '../../tool/src/package/macos.dart';

YamlMap _yaml(String path) =>
    loadYaml(File(path).readAsStringSync()) as YamlMap;

void main() {
  final helper = {
    for (final line in File('services/helper/names.txt').readAsLinesSync())
      line.split('=').first: line.substring(line.indexOf('=') + 1),
  };
  final service = helper['HELPER_SERVICE_NAME']!;
  final unit = helper['HELPER_UNIT_PATH']!;

  group('every delivery step reads the names the hook publishes', () {
    final hook = {
      for (final match
          in RegExp(r"^const (\w+) = '([^']*)';$", multiLine: true).allMatches(
            File(
              'plugins/setup/setup_hooks/lib/src/artifact_set.dart',
            ).readAsStringSync(),
          ))
        match[1]!: match[2]!,
    };
    final root = hook['artifactsDir']!;
    final current = hook['currentName']!;
    final manifest = hook['manifestName']!;
    final cli = hook['cliName']!;
    final cliDir = hook['cliDir']!;

    test('the hook publishes the names the host starts', () {
      expect(hook['coreName'], coreFileName);
      expect(hook['helperName'], service);
      expect(
        File('services/door/src/resident/mod.rs').readAsStringSync(),
        allOf(
          contains('programs.join("${hook['hostName']}")'),
          contains(
            'programs.join("${hook['windowsHostName']!.replaceAll('/', '").join("')}")',
          ),
        ),
      );
      expect(
        File('services/host/src/desktop/system/mod.rs').readAsStringSync(),
        allOf(
          contains('program("$coreFileName")'),
          contains('directory.join("$manifest")'),
        ),
      );
    });

    test('the CMake installs read the set the hook publishes', () {
      const installCore = 'plugins/setup/cmake/install_core.cmake';
      expect(
        RegExp(
          r'^  set\(CORE_ARTIFACTS_DIR "([^"]*)"\)$',
          multiLine: true,
        ).firstMatch(File(installCore).readAsStringSync())?[1],
        '\${CMAKE_CURRENT_SOURCE_DIR}/../$root/\${FLUTTER_TARGET_PLATFORM}',
      );
      final exe = '$service.exe';
      // Each fragment ends where the name does, so a longer name fails too.
      for (final MapEntry(key: path, value: fragments) in {
        for (final path in ['windows/CMakeLists.txt', 'linux/CMakeLists.txt'])
          path: ['/../$installCore")'],
        installCore: [
          '\${CORE_ARTIFACTS_DIR}/$current\\"',
          'set(core_manifest_file \\"\\\${core_set_dir}/$manifest\\")',
        ],
        'windows/packaging/exe/inno_setup.iss': [
          '-Name FlClash,$coreFileName,$service,$cli -ErrorAction',
          "ExpandConstant('{app}\\\\$exe')",
          "ExpandConstant('{app}\\${hook['windowsHostName']!.replaceAll('/', r'\')}')",
          "ExpandConstant('{app}\\$cliDir')",
        ],
      }.entries) {
        final script = File(path).readAsStringSync();
        for (final fragment in fragments) {
          expect(script, contains(fragment), reason: path);
        }
      }
    });

    test('every step finds the host in its app inside the bundle', () {
      final name = hook['hostName']!;
      final app = 'Library/LoginItems/$name.app';
      expect(macosHostPath, '$app/Contents/MacOS/$name');
      for (final (path, fragment) in [
        (
          'services/host/src/engine/app_update/swap.sh',
          '/Contents/$macosHostPath"',
        ),
        ('macos/embed_host.sh', '/$app"'),
        ('services/door/src/resident/mod.rs', '"$app/Contents/MacOS"'),
      ]) {
        expect(File(path).readAsStringSync(), contains(fragment), reason: path);
      }
    });

    test('the packages link to the command line where the hook puts it', () {
      expect(linuxCliPath, '$cliDir/$cli');
    });

    test('Xcode stages the set the hook publishes and copies what it '
        'staged', () {
      final project = File(
        'macos/Runner.xcodeproj/project.pbxproj',
      ).readAsStringSync();
      String phase(String name) => RegExp(
        '/\\* $name \\*/ = \\{\\n(.*?)\\n\\t\\t\\};',
        dotAll: true,
      ).firstMatch(project)![1]!;
      String field(String id, String key) => RegExp(
        '\\t$id /\\* [^*]* \\*/ = \\{[^\\n]*?$key = ([^;\\s]+)',
      ).firstMatch(project)![1]!;

      final copied = [
        for (final build in RegExp(
          r'([0-9A-F]{24}) /\*',
        ).allMatches(phase('Copy Core')))
          field(field(build[1]!, 'fileRef'), 'path'),
      ];
      final stage = phase('Stage Core');
      final outputs =
          RegExp(
            r'\boutputPaths = \((.*?)\);',
            dotAll: true,
          ).firstMatch(stage)?[1] ??
          '';
      final staged = [
        for (final output in RegExp(
          r'"\$\(BUILT_PRODUCTS_DIR\)/([^"]+)"',
        ).allMatches(outputs))
          output[1]!,
      ];

      expect(copied, [coreFileName]);
      expect(staged, unorderedEquals([...copied, hook['hostName'], cli]));
      expect(
        phase('Copy CLI'),
        allOf(
          contains('dstPath = Contents/${p.dirname(macosCliPath)};'),
          contains('dstSubfolderSpec = 1;'),
          contains('/* $cli in Copy CLI */'),
        ),
      );
      expect(p.basename(macosCliPath), cli);
      expect(
        stage,
        allOf(
          contains(
            r'artifacts=\"$SRCROOT/../'
            '$root/macos'
            r'\"',
          ),
          contains(
            r'\"$artifacts/'
            '$current'
            r'\"',
          ),
          contains(
            r'manifest=\"$set_dir/'
            '$manifest'
            r'\"',
          ),
        ),
      );
    });
  });

  test('uninstalling a Linux package removes the unit the Helper writes', () {
    for (final format in ['deb', 'rpm']) {
      final config = _yaml('linux/packaging/$format/make_config.yaml');
      final scripts = (config['postuninstall_scripts'] as YamlList).join('\n');
      expect(
        scripts,
        contains('systemctl disable --now ${unit.split('/').last} '),
        reason: format,
      );
      expect(scripts, contains('rm -f $unit\n'), reason: format);
    }
  });
}
