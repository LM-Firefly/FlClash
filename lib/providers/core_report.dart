import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/host/run.dart';
import 'package:fl_clash/host/run_labels.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'app.dart';
import 'run.dart';

part 'generated/core_report.g.dart';

@Riverpod(keepAlive: true)
class ConfigWarningsState extends _$ConfigWarningsState
    with AutoDisposeNotifierMixin {
  @override
  List<Warning> build() => followRun(
    ref,
    (run) => SelectValue(run.warnings),
    (warnings) => state = warnings.value,
  ).value;
}

@riverpod
List<Warning> liveConfigWarnings(Ref ref) {
  return ref.watch(
    configWarningsStateProvider.select((items) => items.warnings),
  );
}

@riverpod
List<List<Warning>> liveConfigWarningGroups(Ref ref) {
  return ref.watch(liveConfigWarningsProvider).grouped;
}

typedef IgnoredInboundsNotice = ({int profileId, int count});

@Riverpod(keepAlive: true)
class IgnoredInbounds extends _$IgnoredInbounds with AutoDisposeNotifierMixin {
  @override
  IgnoredInboundsNotice? build() => followRun(ref, (run) {
    final profileId = run.applied.profileId;
    return profileId == null || run.ignoredInbounds == 0
        ? null
        : (profileId: profileId, count: run.ignoredInbounds);
  }, (notice) => state = notice);
}

@Riverpod(keepAlive: true)
class CoreStopReason extends _$CoreStopReason with AutoDisposeNotifierMixin {
  @override
  String? build() {
    ref.listen(coreStatusProvider, (_, next) {
      if (next != CoreStatus.disconnected) {
        state = null;
      }
    });
    return _reasonOf(
      followRun(ref, (run) => run.stoppedBy, (failure) {
        if (_reasonOf(failure) case final reason?) state = reason;
      }),
    );
  }

  static String? _reasonOf(RunFailure? failure) => failure == null
      ? null
      : runFailureMessage(failure, currentAppLocalizations);
}

@Riverpod(keepAlive: true)
class SkippedRules extends _$SkippedRules with AutoDisposeNotifierMixin {
  @override
  List<SkippedRule> build() => followRun(
    ref,
    (run) => SelectValue(run.skippedRules),
    (rules) => state = rules.value,
  ).value;
}

@Riverpod(keepAlive: true)
class UnloadedRuleSets extends _$UnloadedRuleSets
    with AutoDisposeNotifierMixin {
  @override
  List<String> build() => followRun(
    ref,
    (run) => SelectValue(run.unloadedRuleSets),
    (names) => state = names.value,
  ).value;
}

@Riverpod(keepAlive: true)
class ServiceFaults extends _$ServiceFaults with AutoDisposeNotifierMixin {
  @override
  List<ServiceFault> build() => followRun(
    ref,
    (run) => SelectValue(run.faults),
    (faults) => state = faults.value,
  ).value;
}
