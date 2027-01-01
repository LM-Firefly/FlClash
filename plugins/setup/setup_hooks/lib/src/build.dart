import 'dart:io';

import 'package:code_assets/code_assets.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;

import 'artifact_set.dart';
import 'dist.dart';
import 'options.dart';
import 'service_builder.dart';
import 'target.dart';

final _log = Logger('setup_hooks');

class BuildRequest {
  const BuildRequest({
    required this.rootDir,
    required this.target,
    this.harnessDir,
  });

  final String rootDir;
  final Target target;

  final String? harnessDir;
}

class BuildReport {
  const BuildReport({
    required this.inputs,
    required this.inputDirectories,
    required this.outputDirectory,
    required this.current,
  });

  final List<String> inputs;

  /// Directories whose listing the build read, so a file added there reruns
  /// the hook.
  final List<String> inputDirectories;

  /// The published set; a directory dependency hashes child names, so a
  /// member removed from it reruns the hook.
  final String outputDirectory;

  /// The pointer installers read to choose the set.
  final String current;
}

Future<BuildReport> buildPlatform(BuildRequest request) async {
  final stopwatch = Stopwatch()..start();
  final target = request.target;
  final rootDir = request.rootDir;
  final config = BuildConfig.load(rootDir: rootDir);
  final harnessInputs = switch (request.harnessDir) {
    null => const <String>[],
    final dir => _packageInputs(dir),
  };

  return _locked(rootDir, target.key, () async {
    final dist = await runDist(
      rootDir: rootDir,
      config: config,
      target: target,
    );
    final configFile = p.join(rootDir, 'build_config.yaml');
    final inputs = {
      ...dist.manifest.files,
      ...harnessInputs,
      if (File(configFile).existsSync()) configFile,
    };
    final ext = target.executableExtension;
    final files = {'$coreName$ext': dist.core};

    final inputDirectories = {...dist.manifest.directories};
    void reads(Set<Uri> built) {
      for (final input in built) {
        final path = input.toFilePath();
        (FileSystemEntity.isDirectorySync(path) ? inputDirectories : inputs)
            .add(path);
      }
    }

    final coreSha256 = target.hasHelper ? dist.manifest.core.sha256 : null;
    if (coreSha256 != null) {
      final helper = await buildHelper(
        rootDir: rootDir,
        helperDir: config.helperDir,
        target: target,
        coreSha256: coreSha256,
      );
      files['$helperName$ext'] = helper.path;
      reads(helper.inputs);
    }
    final host = await buildHost(rootDir: rootDir, target: target);
    files[target.os == OS.windows ? windowsHostName : hostName] = host.path;
    reads(host.inputs);
    final cli = await buildCli(rootDir: rootDir, target: target);
    final isFlat = target.os == OS.macOS;
    files[isFlat ? cliName : '$cliDir/$cliName$ext'] = cli.path;
    reads(cli.inputs);

    final set = await publishSet(
      p.join(rootDir, artifactsDir, target.key),
      files,
      coreSha256: coreSha256,
    );
    _log.info('Done in ${stopwatch.elapsed}: $set');
    return BuildReport(
      inputs: inputs.toList()..sort(),
      inputDirectories: inputDirectories.toList()..sort(),
      outputDirectory: set,
      current: p.join(p.dirname(set), currentName),
    );
  });
}

List<String> _packageInputs(String packageDir) => [
  for (final entry in Directory(
    p.join(packageDir, 'lib'),
  ).listSync(recursive: true))
    if (entry is File) entry.path,
  for (final name in const ['pubspec.yaml', 'pubspec.lock'])
    if (File(p.join(packageDir, name)) case final file when file.existsSync())
      file.path,
];

Future<T> _locked<T>(
  String rootDir,
  String key,
  Future<T> Function() action,
) async {
  final file = File(
    p.join(rootDir, '.dart_tool', 'setup_build_cache', '$key.lock'),
  )..createSync(recursive: true);
  final lock = await file.open(mode: FileMode.append);
  try {
    try {
      await lock.lock(FileLock.exclusive);
    } on FileSystemException {
      _log.info('Waiting for another build of $key');
      await lock.lock(FileLock.blockingExclusive);
    }
    return await action();
  } finally {
    await lock.close();
  }
}
