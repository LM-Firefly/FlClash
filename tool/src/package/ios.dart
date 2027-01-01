import 'dart:io';

import 'package:path/path.dart' as p;

import 'context.dart';
import 'steps.dart';

const iosAppPath = 'build/ios/iphoneos/Runner.app';

/// Innermost first, the order they are signed in.
const iosEntitlements = {
  'PlugIns/PacketTunnel.appex': 'ios/PacketTunnel/PacketTunnel.entitlements',
  'PlugIns/Widget.appex': 'ios/Widget/Widget.entitlements',
  '.': 'ios/Runner/Runner.entitlements',
};

const _groupVariable = r'$(APP_GROUP_IDENTIFIER)';

String expandEntitlements(String source, {required String appGroup}) {
  final expanded = source.replaceAll(_groupVariable, appGroup);
  if (expanded.contains(r'$(')) {
    throw const PackageError(
      'the iOS entitlements hold a build setting the packager does not know',
    );
  }
  return expanded;
}

/// Signed with no identity, only so that the entitlements are in the package:
/// the tools that sign it again read them from the signature.
TargetPlan planIpa(PackageContext context) {
  final name = context.assetName(context.arch, 'ipa');
  final stage = context.stagingPath('ipa');
  final app = p.join(stage, 'Payload', 'Runner.app');
  final output = context.outputPath(name);

  Command sign(String bundle, [List<String> options = const []]) =>
      Command('codesign', ['--force', '--sign', '-', ...options, bundle]);

  return TargetPlan(
    steps: [
      Task('copy $iosAppPath into $stage', () async {
        await recreateDirectory(p.dirname(app));
        await Command('cp', ['-R', context.path(iosAppPath), app]).run();
        final previous = File(output);
        if (previous.existsSync()) previous.deleteSync();
      }),
      Task('sign the frameworks in the app with no identity', () async {
        final frameworks = Directory(p.join(app, 'Frameworks')).listSync();
        for (final framework in frameworks) {
          await sign(framework.path).run();
        }
      }),
      for (final MapEntry(key: place, value: source) in iosEntitlements.entries)
        Task(
          'strip and sign $place of the app with no identity and $source',
          () async {
            final entitlements = File(p.join(stage, p.basename(source)));
            entitlements.writeAsStringSync(
              expandEntitlements(
                File(context.path(source)).readAsStringSync(),
                appGroup: await capture('plutil', [
                  ...['-extract', 'APP_GROUP_IDENTIFIER', 'raw', '-o', '-'],
                  p.join(app, 'Info.plist'),
                ]),
              ),
            );
            final bundle = p.normalize(p.join(app, place));
            final program = p.join(bundle, p.basenameWithoutExtension(bundle));
            // Xcode takes the paths of the build machine out only as it archives.
            await Command('strip', ['-S', program]).run();
            await sign(bundle, ['--entitlements', entitlements.path]).run();
          },
        ),
      Command('codesign', ['--verify', '--deep', '--strict', app]),
      Command('zip', ['-qryX', output, 'Payload'], workingDirectory: stage),
    ],
    artifacts: [PlannedArtifact(name: name, arch: context.arch)],
  );
}
