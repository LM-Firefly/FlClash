part of '../action.dart';

sealed class SetupResult {
  const SetupResult();

  static const applied = _Applied();
  static const failed = _Failed();
}

final class _Applied extends SetupResult {
  const _Applied();
}

final class _Failed extends SetupResult {
  const _Failed();
}

/// [restarted] was joined as the grant was made.
final class _FreshSessionNeeded extends SetupResult {
  final Future<bool> restarted;

  const _FreshSessionNeeded(this.restarted);
}

final class _NoSession extends SetupResult {
  const _NoSession();
}

sealed class _Admission {
  const _Admission();
}

final class _Admitted extends _Admission {
  final DesktopCoreSession? session;

  const _Admitted(this.session);
}

final class _Refused extends _Admission {
  final SetupResult result;

  const _Refused(this.result);
}

typedef _BuildProfileFn =
    Future<BuiltProfile> Function({
      required SetupState setupState,
      required PatchClashConfig patchConfig,
    });

class _SetupConfigApplier {
  _SetupConfigApplier({
    required Ref Function() ref,
    required CoreController Function() core,
    required Future<_Admission> Function(CoreRestart? restart) admit,
    required bool Function(DesktopCoreSession? session) admitsTun,
    required _BuildProfileFn buildProfile,
    required Profile? Function() recoverMissing,
  }) : _readRef = ref,
       _core = core,
       _admit = admit,
       _admitsTun = admitsTun,
       _buildProfile = buildProfile,
       _recoverMissing = recoverMissing;

  final Ref Function() _readRef;
  final CoreController Function() _core;
  final Future<_Admission> Function(CoreRestart? restart) _admit;
  final bool Function(DesktopCoreSession? session) _admitsTun;
  final _BuildProfileFn _buildProfile;
  final Profile? Function() _recoverMissing;

  var lastPushDuration = Duration.zero;

  Ref get _ref => _readRef();

  SetupParams get _setupParams => SetupParams(
    selectedMap: _ref.read(selectedMapProvider),
    options: _ref.read(coreOptionsProvider),
    host: hostSettingsOf(
      _ref.read(patchClashConfigProvider),
      credential: _ref.read(hostCredentialProvider),
      safeMode: _ref.read(safeModeProvider),
    ),
  );

  // The selection reaches the Core through changeProxy and the host settings
  // through a patch, not through an apply.
  SetupParams get _appliedParams =>
      _setupParams.copyWith(selectedMap: const {}, host: null);

  /// What [session] is to run; a write of it goes to that session only.
  PatchClashConfig effectivePatchConfig(
    PatchClashConfig config,
    DesktopCoreSession? session,
  ) {
    final patchConfig = config.forTrafficStatistics(
      _ref.read(appSettingProvider).trafficStatistics,
    );
    if (_ref.read(safeModeProvider)) {
      return patchConfig.copyWith(
        tun: patchConfig.tun.copyWith(enable: false),
        externalController: ExternalControllerStatus.close,
      );
    }
    return patchConfig.copyWith(
      tun: patchConfig.tun.copyWith(
        enable: patchConfig.tun.enable && _admitsTun(session),
      ),
      externalController: effectiveControllerOf(patchConfig, safeMode: false),
    );
  }

  Future<bool> inputsApplied() async {
    final applied = switch (globalState.appliedConfig) {
      AppliedRunning(:final built?) => built.inputs,
      _ => null,
    };
    if (applied == null) {
      return false;
    }
    final profileId = _ref.read(currentProfileIdProvider);
    final SetupState setupState;
    try {
      setupState = await _ref.read(setupStateProvider(profileId).future);
    } catch (_) {
      return false;
    }
    return applied ==
        (
          setupState,
          effectivePatchConfig(
            _ref.read(patchClashConfigProvider),
            _core().session,
          ),
          _ref.read(networkSettingProvider),
          _appliedParams,
        );
  }

  void _reportIgnoredInbounds(int? profileId, int count) {
    _ref
        .read(ignoredInboundsProvider.notifier)
        .value = profileId == null || count == 0
        ? null
        : (profileId: profileId, count: count);
  }

  Future<void> loadConfigWarnings() async {
    try {
      final warnings = await _core().getConfigWarnings();
      _ref.read(configWarningsStateProvider.notifier).report(warnings);
    } catch (error) {
      commonPrint.log(
        'config warnings unavailable: ${compactError(error)}',
        logLevel: coreFailureLogLevel(error),
      );
    }
  }

  /// An apply carries the host settings; a resume that applies nothing sends
  /// them too, for a Core that started from params saved before they did, and
  /// the options, which hand the CA trust a native start checked back to the
  /// app's own check.
  Future<void> _patchHostSettings(
    PatchClashConfig config,
    DesktopCoreSession? session,
  ) async {
    try {
      await _core().updateConfig(
        ConfigPatch(
          externalController: config.externalController.value,
          secret: config.secret,
          externalControllerCors: controllerCorsOf(
            config.externalControllerCors,
          ),
          hostCredential: _ref.read(hostCredentialProvider),
          options: coreOptionsArgOf(_ref.read(coreOptionsProvider)),
        ),
        generation: session?.connectionGeneration,
      );
    } catch (error) {
      commonPrint.log(
        'host settings: ${compactError(error)}',
        logLevel: coreFailureLogLevel(error),
      );
    }
  }

  Future<Profile?> _refreshCurrentProfile() async {
    var profile = _ref.read(currentProfileProvider) ?? _recoverMissing();
    // A refresh failure is surfaced by safeRun; setup keeps the old profile.
    final nextProfile = await globalState.safeRun(
      () => profile?.checkAndUpdateAndCopy(
        validate: (path, key) => _core().validateProfile(path, key),
      ),
    );
    if (nextProfile != null) {
      profile = nextProfile;
      _ref.read(profilesProvider.notifier).put(nextProfile);
    }
    return profile;
  }

  Future<void> _pushToCore({
    required Profile? profile,
    required BuiltProfile? realProfile,
    required SetupParams setupParams,
    required DesktopCoreSession? session,
    required Future<void> Function()? preloadInvoke,
    required FutureOr Function()? onUpdated,
  }) async {
    final yamlString = realProfile?.yaml ?? '';
    if (setupParams.base == null) {
      final configFilePath = await appPath.configFilePath;
      await File(configFilePath).writeAsStringAtomically(yamlString);
    }
    final profileId = profile?.id;
    if (profileId != null) {
      // A Core that ran elevated may have left these root-owned; it
      // reclaims them once it runs elevated again, so the config goes on.
      try {
        await appPath.ensureProviderDirs(profileId);
      } on FileSystemException catch (error) {
        commonPrint.log(
          'provider directories unavailable: ${compactError(error)}',
          logLevel: LogLevel.warning,
        );
      }
    }
    final sync = _ref.read(coreStateSyncProvider);
    var outcome = ApplyOutcome.failed;
    sync.applyStarted();
    try {
      await _core().setupConfig(
        params: setupParams,
        generation: session?.connectionGeneration,
        preloadInvoke: preloadInvoke,
        onApplied: () {
          outcome = realProfile == null
              ? ApplyOutcome.rejected
              : ApplyOutcome.applied;
        },
      );
    } on CoreMethodException catch (error) {
      if (error.kind != 'rejected') {
        rethrow;
      }
      outcome = ApplyOutcome.rejected;
      await loadConfigWarnings();
      _ref.invalidate(activeRulesProvider);
      globalState.appliedConfig = const AppliedFallback();
      await globalState.safeRun(() => onUpdated?.call());
      throw MessageException(error.message);
    } finally {
      sync.applyEnded(profileId, outcome: outcome);
      if (realProfile == null && outcome == ApplyOutcome.rejected) {
        try {
          await preferences.saveAppliedConfigMark(
            const AppliedConfigMark.emptyFallback(),
          );
        } catch (error) {
          commonPrint.log(
            'save applied config mark: ${compactError(error)}',
            logLevel: LogLevel.warning,
          );
        }
      }
    }
  }

  Future<void> _markUnknown() async {
    // Go runs its proxyless default for a rejected config: nothing is known until the push succeeds.
    globalState.appliedConfig = const AppliedUnknown();
    await preferences.saveAppliedConfigMark(const AppliedConfigMark.none());
    if (system.isAndroid) {
      await _ref.read(vpnOptionsProvider.future);
      await preferences.saveShareState(_ref.read(sharedStateProvider));
    }
  }

  Future<void> _recordApplied(
    AppliedConfig applied, {
    required FutureOr Function()? onUpdated,
  }) async {
    await loadConfigWarnings();
    globalState.appliedConfig = applied;
    _ref.invalidate(activeRulesProvider);
    if (applied case AppliedRunning(:final md5)) {
      await preferences.saveAppliedConfigMark(AppliedConfigMark.valid(md5));
    }
    await onUpdated?.call();
  }

  Future<SetupResult> apply({
    bool force = false,
    bool silence = false,
    Future<void> Function()? preloadInvoke,
    FutureOr Function()? onUpdated,
    FutureOr Function()? onUnchanged,
    CoreRestart? restart,
  }) async {
    final profile = await _refreshCurrentProfile();
    commonPrint.log('setup ===> ${profile?.realLabel}');
    final DesktopCoreSession? session;
    switch (await _admit(restart)) {
      case _Refused(:final result):
        return result;
      case _Admitted(session: final admitted):
        session = admitted;
    }
    final pushWatch = Stopwatch()..start();
    final realPatchConfig = effectivePatchConfig(
      _ref.read(patchClashConfigProvider),
      session,
    );
    final networkSetting = _ref.read(networkSettingProvider);
    // Recaptured so _start's catch can roll back after safeRun swallows it.
    (Object, StackTrace)? handoffFailure;
    // Rethrown once the progress ends, so it reaches the caller and not safeRun's banner.
    (Object, StackTrace)? prepareFailure;
    var setupFailed = false;
    var profileFailed = false;
    AppliedConfig? unchanged;
    await globalState.loadingRun(
      () async {
        SetupState? setupState;
        final realProfile = await globalState.safeRun(() async {
          final state = await _ref.read(setupStateProvider(profile?.id).future);
          setupState = state;
          final built = await _buildProfile(
            setupState: state,
            patchConfig: realPatchConfig,
          );
          _reportIgnoredInbounds(state.profileId, built.ignoredInbounds);
          return built;
        }, title: 'build profile');
        profileFailed = realProfile == null;
        final SetupParams setupParams;
        final AppliedConfig onceApplied;
        try {
          setupParams = _setupParams.copyWith(base: realProfile?.base);
          onceApplied = switch ((setupState, realProfile)) {
            (final state?, final built?) => AppliedRunning(built.md5, (
              counts: built.counts,
              inputs: (state, realPatchConfig, networkSetting, _appliedParams),
            )),
            _ => const AppliedFallback(),
          };
          if (onceApplied case AppliedRunning(
            :final md5,
          ) when md5 == globalState.lastConfigMd5 && !force) {
            unchanged = onceApplied;
            return;
          }
          await _markUnknown();
        } catch (e, s) {
          prepareFailure = (e, s);
          return;
        }
        try {
          await _pushToCore(
            profile: profile,
            realProfile: realProfile,
            setupParams: setupParams,
            session: session,
            preloadInvoke: preloadInvoke,
            onUpdated: onUpdated,
          );
        } catch (e, s) {
          setupFailed = true;
          if (preloadInvoke != null) {
            handoffFailure = (e, s);
          }
          rethrow;
        }
        await _recordApplied(onceApplied, onUpdated: onUpdated);
      },
      silence: true,
      tag: !silence ? LoadingTag.proxies : null,
    );
    if (prepareFailure != null) {
      Error.throwWithStackTrace(prepareFailure!.$1, prepareFailure!.$2);
    }
    if (unchanged != null) {
      globalState.appliedConfig = unchanged!;
      await preloadInvoke?.call();
      await loadConfigWarnings();
      await _patchHostSettings(realPatchConfig, session);
      await onUnchanged?.call();
      return SetupResult.applied;
    }
    lastPushDuration = pushWatch.elapsed;
    if (handoffFailure != null) {
      Error.throwWithStackTrace(handoffFailure!.$1, handoffFailure!.$2);
    }
    if (setupFailed || profileFailed) {
      return SetupResult.failed;
    }
    return SetupResult.applied;
  }
}
