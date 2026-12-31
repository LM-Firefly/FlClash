import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import '../../tool/src/ohos/signing.dart';
import '../../tool/src/ohos/tree.dart';

void main() {
  late Directory checkout;
  late String tree;

  void write(String name, String content) => File(p.join(checkout.path, name))
    ..createSync(recursive: true)
    ..writeAsStringSync(content);

  String? read(String name) {
    final file = File(p.join(tree, name));
    return file.existsSync() ? file.readAsStringSync() : null;
  }

  setUp(() {
    checkout = Directory.systemTemp.createTempSync('ohos_tree_');
    tree = p.join(checkout.path, 'build', 'ohos', 'tree');
    write('ohos/pubspec_overrides.yaml', 'dependency_overrides: {}\n');
    write('lib/a.dart', '// é\nold\n');
    write('lib/b.dart', 'b\n');
  });

  tearDown(() => checkout.deleteSync(recursive: true));

  const patch = Patch('lib/a.dart', 'old', 'new', reason: 'Because.');

  void sync({
    List<String> files = const ['lib/a.dart', 'lib/b.dart'],
    List<Patch> patches = const [patch],
  }) => syncTree(
    checkout: checkout.path,
    tree: tree,
    files: files,
    patches: patches,
  );

  test('the tree has the overrides and the patches, the checkout neither', () {
    sync();

    expect(read('pubspec_overrides.yaml'), 'dependency_overrides: {}\n');
    expect(read('lib/a.dart'), '// é\nnew\n');
    expect(
      File(p.join(checkout.path, 'lib/a.dart')).readAsStringSync(),
      '// é\nold\n',
    );
    expect(
      File(p.join(checkout.path, 'pubspec_overrides.yaml')).existsSync(),
      isFalse,
    );
  });

  test('a later run follows the checkout and touches nothing else', () {
    sync();
    final kept = File(p.join(tree, 'lib/a.dart'))
      ..setLastModifiedSync(DateTime(2020));
    File(p.join(tree, 'built')).writeAsStringSync('x');
    write('lib/c.dart', 'c\n');

    sync(files: ['lib/a.dart', 'lib/c.dart']);

    expect(kept.lastModifiedSync(), DateTime(2020));
    expect(read('lib/b.dart'), isNull);
    expect(read('lib/c.dart'), 'c\n');
    expect(read('built'), 'x');
  });

  const manifest = 'ohos/AppScope/app.json5';
  const signing = 'ohos/signing.local.json';
  const original = '{"app": {"bundleName": "com.follow.clash"}}\n';

  void syncNamed() =>
      sync(files: [manifest], patches: [?bundlePatch(checkout.path)]);

  test('the local bundle name replaces the one in the tree', () {
    write(manifest, original);
    syncNamed();
    expect(read(manifest), original);

    write(signing, '{"bundleName": "com.example.mine"}');
    syncNamed();

    expect(read(manifest), '{"app": {"bundleName": "com.example.mine"}}\n');
    expect(read(signing), isNull);
    expect(File(p.join(checkout.path, manifest)).readAsStringSync(), original);
  });

  test('another bundle name drops what was compiled under the last', () {
    const compiled = ['ohos/entry/build/a', 'ohos/.hvigor/b'];
    write(manifest, original);
    syncNamed();
    void compile() {
      for (final name in compiled) {
        File(p.join(tree, name)).createSync(recursive: true);
      }
    }

    compile();
    syncNamed();
    expect(compiled.map(read), everyElement(isNotNull));

    write(signing, '{"bundleName": "com.example.mine"}');
    syncNamed();
    expect(compiled.map(read), everyElement(isNull));

    compile();
    syncNamed();
    expect(compiled.map(read), everyElement(isNotNull));

    File(p.join(checkout.path, signing)).deleteSync();
    syncNamed();
    expect(compiled.map(read), everyElement(isNull));
  });

  test('a local file of any other shape stops the build', () {
    for (final content in [
      '',
      '{}',
      '[]',
      '{"bundleName": ""}',
      '{"bundleName": 1}',
      '{"bundleName": "a", "vendor": "b"}',
    ]) {
      write(signing, content);
      expect(
        () => bundlePatch(checkout.path),
        throwsA(isA<OhosBuildException>()),
        reason: content,
      );
    }
  });

  test('a file deleted but not staged goes from the tree', () {
    sync();
    File(p.join(checkout.path, 'lib/b.dart')).deleteSync();

    sync();

    expect(read('lib/b.dart'), isNull);
  });

  test('a patch that no longer fits fails and says why', () {
    write('lib/a.dart', 'rewritten\n');

    expect(
      sync,
      throwsA(
        isA<OhosBuildException>().having(
          (error) => error.message,
          'message',
          allOf(contains('lib/a.dart'), contains('Because.')),
        ),
      ),
    );
    expect(
      () => sync(files: ['lib/b.dart']),
      throwsA(isA<OhosBuildException>()),
    );
  });

  test('overrides in the checkout itself are refused', () {
    write('pubspec_overrides.yaml', 'dependency_overrides: {}\n');

    expect(sync, throwsA(isA<OhosBuildException>()));
  });

  test('the bundle name patch fits this checkout', () {
    write(signing, '{"bundleName": "com.example.mine"}');
    final patch = bundlePatch(checkout.path)!;

    expect(
      patch.apply(File(patch.file).readAsStringSync()),
      contains('"bundleName": "com.example.mine"'),
    );
  });

  test('the patch fits this checkout', () {
    final patched = sqlitePatch.apply(
      File(sqlitePatch.file).readAsStringSync(),
    );
    final hooks = (loadYaml(patched) as YamlMap)['hooks'] as YamlMap;
    final defines = hooks['user_defines'] as YamlMap;
    expect((defines['sqlite3'] as YamlMap)['source'], 'system');
  });

  test('every fork is pinned to a commit and stays out of the root lock', () {
    final overrides =
        (loadYaml(File('ohos/pubspec_overrides.yaml').readAsStringSync())
                as YamlMap)['dependency_overrides']
            as YamlMap;
    final packages =
        (loadYaml(File('pubspec.lock').readAsStringSync())
                as YamlMap)['packages']
            as YamlMap;

    for (final MapEntry(key: name, :value) in overrides.entries) {
      if (value case {'git': {'ref': final String ref}}) {
        expect(ref, matches(RegExp(r'^[0-9a-f]{40}$')), reason: '$name');
        final locked = packages[name] as YamlMap?;
        expect(locked?['source'], isNot('git'), reason: '$name');
      }
    }
  });

  test('a HarmonyOS half with no Dart side is named', () {
    const overrides = '  a:\n  a_ohos:\n  b_ohos:\n';
    const registrant =
        "import 'package:b_ohos/b_ohos.dart' as b_ohos;\n"
        'a_ohos.APluginOhos.registerWith();';

    expect(unregistered(overrides, registrant), ['b_ohos']);
  });

  test('signing names every setting it lacks', () {
    Matcher lacks(String keys) => throwsA(
      isA<OhosBuildException>().having(
        (error) => error.message,
        'message',
        endsWith('lacks $keys'),
      ),
    );

    write(signing, '{"bundleName": "a", "keystore": "k", "keyAlias": ""}');
    expect(
      () => signingSettings(checkout.path, install: false),
      lacks('certificate, profile, keyAlias, passwordFile'),
    );

    write(
      signing,
      '{"bundleName": "a", "certificate": "c", "profile": "p", '
      '"keystore": "k", "keyAlias": "l", "passwordFile": "w"}',
    );
    expect(signingSettings(checkout.path, install: false), hasLength(6));
    expect(bundlePatch(checkout.path), isNotNull);
    expect(
      () => signingSettings(checkout.path, install: true),
      lacks('device'),
    );
  });

  test('the password is kept out of what the tools print', () {
    final arguments = signArguments(
      checkout.path,
      const {
        'certificate': 'c',
        'profile': 'p',
        'keystore': 'k',
        'keyAlias': 'l',
      },
      password: 'secret',
      input: 'in',
      output: 'out',
    );

    expect(masked(arguments.join(' '), 'secret'), isNot(contains('secret')));
    expect(installArguments('phone', 'a.hap').take(2), ['-t', 'phone']);
  });

  group('libraryProblem', () {
    String readelf(String machine, List<String> needed) => [
      '  Machine:                           $machine',
      for (final name in needed)
        '  0x0000000000000001 (NEEDED)       Shared library: [$name]',
    ].join('\n');

    test('accepts what the HarmonyOS SDK links', () {
      expect(
        libraryProblem(readelf('AArch64', ['libc.so', 'libace_napi.z.so'])),
        isNull,
      );
    });

    test('rejects desktop Linux and other architectures', () {
      expect(
        libraryProblem(readelf('AArch64', ['libm.so.6', 'libc.so.6'])),
        contains('libc.so.6'),
      );
      expect(
        libraryProblem(readelf('Advanced Micro Devices X86-64', ['libc.so'])),
        isNotNull,
      );
    });
  });
}
