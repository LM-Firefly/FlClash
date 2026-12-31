import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/host/app_host.dart';
import 'package:fl_clash/host/run.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'app.dart';
import 'config.dart';

part 'generated/run.g.dart';

@Riverpod(keepAlive: true)
class RunState extends _$RunState {
  @override
  RunStatus build() => followTopic(
    ref,
    runTopic,
    usual: RunStatus.initial,
    show: (run) => state = run,
  );
}

@Riverpod(keepAlive: true)
class RunNotices extends _$RunNotices {
  @override
  List<RunNotice> build() => followTopic(
    ref,
    noticesTopic,
    usual: const [],
    show: (notices) => state = notices,
  );
}

@Riverpod(keepAlive: true)
class OnDemandRules extends _$OnDemandRules {
  @override
  JudgedRules? build() => followTopic(
    ref,
    onDemandRulesTopic,
    usual: null,
    show: (rules) => state = rules,
  );
}

@Riverpod(keepAlive: true)
class Network extends _$Network {
  @override
  NetworkReport? build() => followTopic(
    ref,
    networkTopic,
    usual: null,
    show: (report) => state = report,
  );
}

/// The user may have turned it off in the system, whatever the setting says.
@Riverpod(keepAlive: true)
class StartsAtLogin extends _$StartsAtLogin {
  @override
  bool build() {
    final isWanted = ref.watch(
      appSettingProvider.select((state) => state.autoLaunch),
    );
    final isOn = followTopic(
      ref,
      autostartTopic,
      usual: null,
      show: (isOn) => state = isOn ?? isWanted,
    );
    return isOn ?? isWanted;
  }

  Future<void> set(bool value) => host.client.setAutostart(value);
}

/// What the VPN would be started with now.
@Riverpod(keepAlive: true)
class VpnOptionsState extends _$VpnOptionsState {
  @override
  VpnOptions? build() => followTopic(
    ref,
    vpnOptionsTopic,
    usual: null,
    show: (options) => state = options,
  );
}

/// The password this client is to ask the user for, until it is answered or
/// not wanted any more.
@Riverpod(keepAlive: true)
class WantedPassword extends _$WantedPassword {
  @override
  PasswordRequest? build() => _own(
    followTopic(
      ref,
      passwordTopic,
      usual: null,
      show: (request) => state = _own(request),
    ),
  );

  PasswordRequest? _own(PasswordRequest? request) =>
      request != null && request.client == host.client.session?.client
      ? request
      : null;
}

Future<T> decideByRun<T extends Object>(
  Ref ref,
  T? Function(RunStatus run) decide,
) {
  final decided = Completer<T>();
  void look(RunStatus run) {
    final answer = decided.isCompleted ? null : decide(run);
    if (answer != null) {
      decided.complete(answer);
    }
  }

  final watched = ref.listen(runStateProvider, (_, run) => look(run));
  look(ref.read(runStateProvider));
  return decided.future.whenComplete(watched.close);
}

/// Watched instead, it would wait for a frame, which a hidden window draws none of.
T followRun<T>(
  Ref ref,
  T Function(RunStatus run) select,
  void Function(T value) show,
) {
  ref.listen(runStateProvider.select(select), (_, next) => show(next));
  return select(ref.read(runStateProvider));
}

@Riverpod(keepAlive: true)
class McpHandedState extends _$McpHandedState {
  @override
  String? build() => followTopic(
    ref,
    mcpHandedTopic,
    usual: null,
    show: (handed) => state = handed,
  );
}

@riverpod
class McpFaultState extends _$McpFaultState {
  @override
  McpFault? build() => system.hasTunnelExtension
      ? switch (ref.watch(tunnelUpProvider.select((up) => up?.mcpFault))) {
          null => null,
          'port_taken' => McpFault.portTaken,
          _ => McpFault.other,
        }
      : followTopic(
          ref,
          mcpFaultTopic,
          usual: null,
          show: (fault) => state = fault,
        );
}
