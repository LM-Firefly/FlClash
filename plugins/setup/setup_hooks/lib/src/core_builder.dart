import 'dart:io';

import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;

import 'build.dart';
import 'error.dart';
import 'logging.dart';
import 'ohos.dart';
import 'options.dart' as options;
import 'path_remap.dart';
import 'skip.dart';
import 'target.dart';
import 'util.dart';

typedef CoreBuildFunction = Future<BuildReport> Function(BuildRequest request);

final _log = Logger('setup_hooks');

final class CoreBuilder implements Builder {
  const CoreBuilder({
    CoreBuildFunction build = buildPlatform,
    StreamedCommand command = runCommandStream,
  }) : _build = build,
       _command = command;

  final CoreBuildFunction _build;
  final StreamedCommand _command;

  @override
  Future<void> run({
    required BuildInput input,
    required BuildOutputBuilder output,
    Logger? logger,
  }) async {
    try {
      await _run(input: input, output: output);
    } finally {
      closeLogging();
    }
  }

  Future<void> _run({
    required BuildInput input,
    required BuildOutputBuilder output,
  }) async {
    final BuildReport report;
    try {
      if (skipsBuild(
        input: input,
        output: output,
        variable: skipCoreVariable,
      )) {
        initLogging(logFile: hookLogPath(repositoryRoot(input)));
        _log.info(
          '=== ${DateTime.now().toIso8601String()} skipped: '
          '$skipCoreVariable=1 pid $pid',
        );
        return;
      }
      final sdk = input.config.buildCodeAssets
          ? ohosSdk(input.config.code)
          : null;
      if (sdk != null) {
        await _buildOhos(input: input, output: output, sdk: sdk);
        return;
      }
      final request = requestFor(input);
      if (request == null) return;
      initLogging(logFile: hookLogPath(request.rootDir));
      _log.info(
        '=== ${DateTime.now().toIso8601String()} ${request.target} pid $pid',
      );
      report = await _build(request);
    } on BuildException catch (error, stackTrace) {
      throw BuildError(
        message: error.message,
        wrappedException: error,
        wrappedTrace: stackTrace,
      );
    } on CommandFailedException catch (error, stackTrace) {
      throw BuildError(
        message: error.toString(),
        wrappedException: error,
        wrappedTrace: stackTrace,
      );
    } on ProcessException catch (error, stackTrace) {
      throw InfraError(
        message: 'Cannot run ${error.executable}: ${error.message}',
        wrappedException: error,
        wrappedTrace: stackTrace,
      );
    } on FileSystemException catch (error, stackTrace) {
      throw InfraError(
        message: error.toString(),
        wrappedException: error,
        wrappedTrace: stackTrace,
      );
    }
    output.dependencies.addAll([
      for (final path in report.inputs) Uri.file(path),
      for (final path in report.inputDirectories) Uri.directory(path),
      Uri.directory(report.outputDirectory),
      Uri.file(report.current),
    ]);
  }

  Future<void> _buildOhos({
    required BuildInput input,
    required BuildOutputBuilder output,
    required String sdk,
  }) async {
    final rootDir = repositoryRoot(input);
    initLogging(logFile: hookLogPath(rootDir));
    _log.info('=== ${DateTime.now().toIso8601String()} $ohosTriple pid $pid');
    final config = options.BuildConfig.load(rootDir: rootDir);
    final workspace = p.join(rootDir, options.concordDir);
    await buildOhosLibrary(
      input: input,
      output: output,
      sdk: sdk,
      workspace: workspace,
      library: 'libconcord_ohos.so',
      name: 'libconcord.so',
      fileName: 'libconcord.so',
      cargoArguments: const ['-p', 'concord-ohos'],
      environment: {
        'CONCORD_PRODUCT_NAME': config.productName,
        ...trimmedPathEnvironment(
          checkoutDir: rootDir,
          toolchainDir: workspace,
          targetTriple: ohosTriple,
        ),
      },
      run: _command,
    );
    final tunnel = p.join(rootDir, 'services', 'tunnel');
    await buildOhosLibrary(
      input: input,
      output: output,
      sdk: sdk,
      workspace: tunnel,
      library: 'libtunnel.so',
      name: 'libtunnel.so',
      fileName: 'libtunnel.so',
      // Only here, or `host` would link a library of it too.
      cargoCommand: 'rustc',
      cargoArguments: const ['--lib', '--crate-type', 'cdylib'],
      environment: trimmedPathEnvironment(
        checkoutDir: rootDir,
        toolchainDir: tunnel,
        targetTriple: ohosTriple,
      ),
      run: _command,
    );
    final settings = File(p.join(rootDir, 'build_config.yaml'));
    if (settings.existsSync()) output.dependencies.add(settings.uri);
  }

  BuildRequest? requestFor(BuildInput input) {
    if (!input.config.buildCodeAssets) return null;
    final code = input.config.code;
    // Android's Core is the library the :core Gradle module builds.
    if (!const [OS.linux, OS.macOS, OS.windows].contains(code.targetOS)) {
      return null;
    }
    final target = Target(code.targetOS, code.targetArchitecture);
    // Fails here, before any build, for an architecture without a Core.
    target.triple;

    final rootDir = repositoryRoot(input);
    if (!Directory(p.join(rootDir, options.concordDir)).existsSync()) {
      throw InfraError(
        message:
            'The Concord workspace ${options.concordDir} is missing from $rootDir',
      );
    }
    return BuildRequest(
      rootDir: rootDir,
      harnessDir: p.join(p.fromUri(input.packageRoot), 'setup_hooks'),
      target: target,
    );
  }

  String repositoryRoot(BuildInput input) {
    final packageRoot = p.fromUri(input.packageRoot);
    final rootDir = p.normalize(p.join(packageRoot, '..', '..'));
    if (!File(p.join(rootDir, 'pubspec.yaml')).existsSync()) {
      throw InfraError(
        message:
            'The setup package must live at plugins/setup of the FlClash '
            'repository; $rootDir has no pubspec.yaml',
      );
    }
    return rootDir;
  }
}
