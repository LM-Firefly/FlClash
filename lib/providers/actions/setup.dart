part of '../action.dart';

@Riverpod(keepAlive: true)
class SetupAction extends _$SetupAction {
  late final RunHost _host = switch (ref.read(coreHostingProvider)) {
    ChildProcessHosting() => const ListenerRun(),
    AndroidServiceHosting(:final service) => ListenerRun(
      CoreHere(() => _openService(service), onLost: _tellLost),
    ),
    TunnelHosting(:final host) => TunnelRun(
      ref,
      host,
      CoreHere(host.openOfflineCore, onLost: () {}),
      onLost: _tellLost,
    ),
  };

  @override
  void build() {}

  Future<ConcordLibrary> _openService(Service service) async {
    final failure = await service.init();
    if (failure.isNotEmpty) {
      throw StateError(failure);
    }
    return concordLibraryOf(DynamicLibrary.open('libconcord.so'));
  }

  void _tellLost([String? code]) {
    if (!ref.mounted) return;
    final message = runFailureMessage(
      RunFailure(code: code),
      currentAppLocalizations,
    );
    commonPrint.log(message, logLevel: LogLevel.warning);
    ref.read(coreStopReasonProvider.notifier).value = message;
    if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
      dialogs.showBanner(message, level: BannerLevel.error);
    }
  }

  /// Completes once the first config had its outcome, or the Core is there to
  /// be given one [afterCrash].
  Future<void> begin({required bool afterCrash}) async {
    final opened = globalState.safeRun(() async {
      await _host.open();
      return true;
    });
    await host.client.beginRun(afterCrash: afterCrash);
    final isOpen = await opened ?? false;
    if (!afterCrash) {
      final autoRun = ref.read(appSettingProvider).autoRun;
      await globalState.safeRun(() => _host.restore(autoRun: autoRun));
    }
    // An extension's Core is there only while its tunnel is up.
    if (isOpen && ref.read(coreHostingProvider) is! TunnelHosting) {
      await decideByRun(
        ref,
        (run) =>
            !run.applying &&
                (run.core == CoreStatus.connected ||
                    run.core == CoreStatus.disconnected &&
                        (run.stoppedBy != null || run.session > 0))
            ? true
            : null,
      );
    }
  }

  Future<void> setRunning(bool running) => _host.setRunning(running);

  Future<void> resume({required bool on}) => _host.resume(on: on);

  Future<void> restartCore() => _host.restartCore();

  Future<void> restartVpn() => globalState.safeRun(host.client.renewRun);

  Future<void> restartTunnel(TunnelRestartTarget target) async {
    if (_host case final TunnelRun run) await run.restartFrom(target);
  }

  /// False when the Core refused the config, or there is none to take it.
  Future<bool> applyProfile() => _applyWith(() => host.client.applyConfig());

  Future<bool> _applyWith(Future<void> Function() apply) async {
    final applied = await globalState.loadingRun(
      () => _apply(apply),
      tag: LoadingTag.proxies,
      silence: true,
    );
    return applied ?? false;
  }

  Future<bool> _apply(Future<void> Function() apply) async {
    try {
      await apply();
      return true;
    } on CoreMethodException catch (error) {
      if (!error.isCoreUnavailable) {
        dialogs.showBanner(
          userFacingErrorMessage(error, currentAppLocalizations),
          level: BannerLevel.error,
        );
      }
      return false;
    }
  }

  void applyProfileLater() {
    unawaited(globalState.safeRun(host.client.applyConfigLater));
  }

  /// For leaving an editor: what the Core already runs is not sent again.
  void autoApplyProfile() => runAfterFrame(applyProfile);

  /// For leaving an editor of what [RunStatus.unapplied] tells.
  void autoApplyEdits() =>
      runAfterFrame(() => _applyWith(() => host.client.applyOwnEdits()));

  /// The whole config the profile's recipe makes, as the Core would run it.
  Future<String> getProfileWithId(int profileId) async {
    try {
      return await host.client.previewConfig(profileId);
    } catch (error) {
      dialogs.showBanner(
        userFacingErrorMessage(error, currentAppLocalizations),
        level: BannerLevel.error,
      );
    }
    return '';
  }
}
