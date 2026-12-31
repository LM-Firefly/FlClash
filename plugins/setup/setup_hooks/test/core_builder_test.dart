import 'dart:convert';
import 'dart:io';

import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';
import 'package:path/path.dart' as p;
import 'package:setup_hooks/src/build.dart';
import 'package:setup_hooks/src/core_builder.dart';
import 'package:setup_hooks/src/error.dart';
import 'package:setup_hooks/src/ohos.dart';
import 'package:setup_hooks/src/skip.dart';
import 'package:test/test.dart';

void main() {
  late Directory repository;
  late Directory packageRoot;
  late Directory outputShared;

  setUp(() {
    repository = Directory.systemTemp.createTempSync('setup_core_builder_');
    repository = Directory(repository.resolveSymbolicLinksSync());
    File(
      p.join(repository.path, 'pubspec.yaml'),
    ).writeAsStringSync('name: x\n');
    Directory(p.join(repository.path, 'concord')).createSync();
    packageRoot = Directory(p.join(repository.path, 'plugins', 'setup'))
      ..createSync(recursive: true);
    outputShared = Directory(p.join(repository.path, 'out'))..createSync();
  });

  tearDown(() {
    repository.deleteSync(recursive: true);
  });

  BuildInput buildInput({
    required OS os,
    required Architecture architecture,
    bool codeAssets = true,
    Uri? compiler,
    Directory? package,
  }) {
    final builder = BuildInputBuilder()
      ..setupShared(
        packageRoot: (package ?? packageRoot).uri,
        packageName: 'setup',
        outputDirectoryShared: outputShared.uri,
        outputFile: repository.uri.resolve('output.json'),
      )
      ..setupBuildInput()
      ..config.setupBuild(linkingEnabled: false);
    if (codeAssets) {
      CodeAssetExtension(
        targetArchitecture: architecture,
        targetOS: os,
        linkModePreference: LinkModePreference.dynamic,
        cCompiler: compiler == null
            ? null
            : CCompilerConfig(
                compiler: compiler,
                archiver: compiler.resolve('llvm-ar'),
                linker: compiler.resolve('ld.lld'),
              ),
        android: os == OS.android ? AndroidCodeConfig(targetNdkApi: 23) : null,
      ).setupBuildInput(builder);
    }
    return builder.build();
  }

  group('requestFor', () {
    test('has nothing to build without code assets or on iOS', () {
      const builder = CoreBuilder();

      expect(
        builder.requestFor(
          buildInput(
            os: OS.linux,
            architecture: Architecture.x64,
            codeAssets: false,
          ),
        ),
        isNull,
      );
      expect(
        builder.requestFor(
          buildInput(os: OS.iOS, architecture: Architecture.arm64),
        ),
        isNull,
      );
    });

    test('resolves the repository and target from the hook input', () {
      final request = const CoreBuilder().requestFor(
        buildInput(os: OS.linux, architecture: Architecture.x64),
      )!;

      expect(request.rootDir, repository.path);
      expect(request.harnessDir, p.join(packageRoot.path, 'setup_hooks'));
      expect(request.target.os, OS.linux);
      expect(request.target.architecture, Architecture.x64);
    });

    test('builds whichever macOS slice Flutter asks for', () {
      for (final architecture in [Architecture.arm64, Architecture.x64]) {
        final request = const CoreBuilder().requestFor(
          buildInput(os: OS.macOS, architecture: architecture),
        )!;

        expect(request.target.architecture, architecture);
      }
    });

    test('leaves Android to the :core Gradle module', () {
      final bin = p.join(repository.path, 'ndk', 'prebuilt', 'host', 'bin');

      expect(
        const CoreBuilder().requestFor(
          buildInput(
            os: OS.android,
            architecture: Architecture.arm64,
            compiler: Uri.file(p.join(bin, 'clang')),
          ),
        ),
        isNull,
      );
    });

    test('rejects an architecture without a Core', () {
      expect(
        () => const CoreBuilder().requestFor(
          buildInput(os: OS.windows, architecture: Architecture.ia32),
        ),
        throwsA(isA<BuildException>()),
      );
    });

    test('fails when the Concord workspace is missing', () {
      Directory(p.join(repository.path, 'concord')).deleteSync();

      expect(
        () => const CoreBuilder().requestFor(
          buildInput(os: OS.linux, architecture: Architecture.x64),
        ),
        throwsA(isA<InfraError>()),
      );
    });

    test('fails when the package is not inside the repository', () {
      final elsewhere = Directory(
        p.join(repository.path, 'elsewhere', 'plugins', 'setup'),
      )..createSync(recursive: true);

      expect(
        () => const CoreBuilder().requestFor(
          buildInput(
            os: OS.linux,
            architecture: Architecture.x64,
            package: elsewhere,
          ),
        ),
        throwsA(isA<InfraError>()),
      );
    });
  });

  group('run', () {
    test(
      'reports read files, listed directories and written directories as dependencies',
      () async {
        final manifest = p.join(repository.path, 'concord', 'Cargo.toml');
        final sources = p.join(repository.path, 'concord', 'xtask', 'src');
        final coreDir = p.join(repository.path, 'libclash', 'linux-x64');
        final set = p.join(coreDir, '0123456789abcdef');
        final current = p.join(coreDir, 'current');
        BuildRequest? seen;
        final builder = CoreBuilder(
          build: (request) async {
            seen = request;
            return BuildReport(
              inputs: [manifest],
              inputDirectories: [sources],
              outputDirectory: set,
              current: current,
            );
          },
        );
        final output = BuildOutputBuilder();

        await builder.run(
          input: buildInput(os: OS.linux, architecture: Architecture.x64),
          output: output,
        );

        expect(seen?.target.os, OS.linux);
        expect(seen?.target.architecture, Architecture.x64);
        expect(BuildOutput(output.json).dependencies, [
          Uri.file(manifest),
          Uri.directory(sources),
          Uri.directory(set),
          Uri.file(current),
        ]);
      },
    );

    test(
      'builds the HarmonyOS core and the tunnel when its SDK does the compiling',
      () async {
        final sdk = p.join(repository.path, 'openharmony', 'native');
        File(
          p.join(sdk, 'build', 'cmake', 'ohos.toolchain.cmake'),
        ).createSync(recursive: true);
        Directory(
          p.join(repository.path, 'services', 'tunnel'),
        ).createSync(recursive: true);
        final source = p.join(repository.path, 'concord', 'a b.rs');
        final settings = File(p.join(repository.path, 'build_config.yaml'))
          ..writeAsStringSync('product_name: Test\n');
        final built = <String>[];
        late List<String> arguments;
        late List<String> tunnelArguments;
        late Map<String, String> variables;
        final builder = CoreBuilder(
          build: (_) async => throw StateError('the desktop core'),
          command: (executable, args, {workingDirectory, environment}) async {
            final isCore = args.contains('concord-ohos');
            if (isCore) {
              arguments = args;
              variables = environment!;
            } else {
              tunnelArguments = args;
            }
            built.add(workingDirectory!);
            final library = isCore ? 'libconcord_ohos' : 'libtunnel';
            final target = args[args.indexOf('--target-dir') + 1];
            final release = p.join(target, ohosTriple, 'release');
            File(p.join(release, '$library.so'))
              ..createSync(recursive: true)
              ..writeAsStringSync(isCore ? 'core' : 'tunnel');
            File(p.join(release, '$library.d')).writeAsStringSync(
              isCore
                  ? '$release/$library.so: '
                        '${source.replaceAll(' ', r'\ ')} /src/lib.rs\n'
                  : '$release/$library.so: /tunnel/lib.rs\n',
            );
          },
        );
        final output = BuildOutputBuilder();
        final input = buildInput(
          os: OS.linux,
          architecture: Architecture.arm64,
          compiler: Uri.file(p.join(sdk, 'llvm', 'bin', 'clang')),
        );

        await builder.run(input: input, output: output);

        expect(arguments, containsAllInOrder(['--target', ohosTriple]));
        expect(arguments, containsAllInOrder(['-p', 'concord-ohos']));
        expect(tunnelArguments.first, 'rustc');
        expect(tunnelArguments, containsAllInOrder(['--crate-type', 'cdylib']));
        expect(
          variables['CC_aarch64_unknown_linux_ohos'],
          p.join(sdk, 'llvm', 'bin', 'aarch64-unknown-linux-ohos-clang'),
        );
        expect(built, [
          p.join(repository.path, 'concord'),
          p.join(repository.path, 'services', 'tunnel'),
        ]);
        final result = BuildOutput(output.json);
        expect(
          [
            for (final asset in result.assets.code)
              (
                p.basename(p.fromUri(asset.file)),
                File.fromUri(asset.file!).readAsStringSync(),
              ),
          ],
          [('libconcord.so', 'core'), ('libtunnel.so', 'tunnel')],
        );
        expect(result.dependencies, [
          Uri.file(source),
          Uri.file('/src/lib.rs'),
          Uri.file('/tunnel/lib.rs'),
          settings.uri,
        ]);
      },
    );

    test('declares no dependencies when nothing is built', () async {
      var built = false;
      final builder = CoreBuilder(
        build: (_) async {
          built = true;
          throw StateError('unreachable');
        },
      );
      final output = BuildOutputBuilder();

      await builder.run(
        input: buildInput(os: OS.iOS, architecture: Architecture.arm64),
        output: output,
      );

      expect(built, isFalse);
      expect(BuildOutput(output.json).dependencies, isEmpty);
    });

    group('with a skip variable', () {
      Future<ProcessResult> run(Map<String, String> variables, {OS? os}) {
        final input = File(p.join(repository.path, 'input.json'))
          ..writeAsStringSync(
            jsonEncode(
              buildInput(
                os: os ?? OS.current,
                architecture: Architecture.arm64,
              ).json,
            ),
          );
        return Process.run(
          Platform.resolvedExecutable,
          [p.join('test', 'skip_probe.dart'), '--config=${input.path}'],
          includeParentEnvironment: false,
          environment: {
            for (final MapEntry(:key, :value) in Platform.environment.entries)
              if (!{skipCoreVariable, skipBridgeVariable}.contains(key))
                key: value,
            ...variables,
          },
        );
      }

      test('builds nothing, and has Flutter ask again next time', () async {
        final result = await run({skipCoreVariable: '1'});

        expect(result.exitCode, 0, reason: '${result.stderr}');
        expect(result.stdout, isNot(contains('built')));
        final json = jsonDecode(
          File(p.join(repository.path, 'output.json')).readAsStringSync(),
        );
        expect(BuildOutput(json as Map<String, Object?>).dependencies, [
          packageRoot.uri.resolve('hook/'),
        ]);
        final log = File(
          p.join(
            repository.path,
            '.dart_tool',
            'setup_build_cache',
            'hook.log',
          ),
        ).readAsStringSync();
        expect(log, contains('skipped: $skipCoreVariable=1'));
      });

      test('builds without it, with another value or for bridge', () async {
        for (final variables in [
          <String, String>{},
          {skipCoreVariable: '0'},
          {skipCoreVariable: ''},
          {skipBridgeVariable: '1'},
        ]) {
          final result = await run(variables);
          expect(result.stdout, contains('built'), reason: '$variables');
        }
      });

      test('refuses to build an app for another system', () async {
        final result = await run({skipCoreVariable: '1'}, os: OS.android);

        expect(result.exitCode, isNot(0));
        expect(result.stderr, contains('unset it to build for android'));
      });
    });

    test('reports a failed compile as a build failure', () {
      final builder = CoreBuilder(
        build: (_) async => throw CommandFailedException(
          executable: 'go',
          arguments: const ['build'],
          exitCode: 2,
          stdout: '',
          stderr: 'undefined: x',
        ),
      );

      expect(
        builder.run(
          input: buildInput(os: OS.linux, architecture: Architecture.x64),
          output: BuildOutputBuilder(),
        ),
        throwsA(
          isA<BuildError>().having(
            (error) => error.message,
            'message',
            contains('undefined: x'),
          ),
        ),
      );
    });

    test('reports a vanished build input as an infrastructure failure', () {
      final builder = CoreBuilder(
        build: (_) async => throw const FileSystemException(
          'Cannot open file',
          'concord/Cargo.toml',
        ),
      );

      expect(
        builder.run(
          input: buildInput(os: OS.linux, architecture: Architecture.x64),
          output: BuildOutputBuilder(),
        ),
        throwsA(
          isA<InfraError>().having(
            (error) => error.message,
            'message',
            contains('concord/Cargo.toml'),
          ),
        ),
      );
    });

    test('reports a missing toolchain as an infrastructure failure', () {
      final builder = CoreBuilder(
        build: (_) async =>
            throw const ProcessException('go', ['version'], 'not found'),
      );

      expect(
        builder.run(
          input: buildInput(os: OS.linux, architecture: Architecture.x64),
          output: BuildOutputBuilder(),
        ),
        throwsA(
          isA<InfraError>().having(
            (error) => error.message,
            'message',
            contains('go'),
          ),
        ),
      );
    });
  });
}
