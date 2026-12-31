import 'dart:io';

import '../ohos/tree.dart';
import 'context.dart';
import 'steps.dart';

TargetPlan planHap(PackageContext context) {
  final name = context.assetName(context.arch, 'hap');
  return TargetPlan(
    steps: [
      Task('copy $unsignedHapPath to ${context.outputPath(name)}', () async {
        File(context.path(unsignedHapPath)).copySync(context.outputPath(name));
      }),
    ],
    artifacts: [PlannedArtifact(name: name, arch: context.arch)],
  );
}
