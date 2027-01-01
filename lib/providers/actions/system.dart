part of '../action.dart';

@Riverpod(keepAlive: true)
class SystemAction extends _$SystemAction {
  CoreController get _core => ref.read(coreHandlerProvider);

  Future<void>? _exiting;

  @override
  void build() {}

  Future<List<Package>> getPackages() async {
    final packages = switch (installedApps) {
      final apps? => await readInstalledApps(apps),
      null => const <Package>[],
    };
    if (!listEquals(packages, ref.read(packagesProvider))) {
      ref.read(packagesProvider.notifier).value = packages;
    }
    return ref.read(packagesProvider);
  }

  Future<List<String>> getChinaPackageNames() async {
    return switch (installedApps) {
      final apps? => await readChineseApps(apps),
      null => const [],
    };
  }

  Future<bool> isInstalledAppsPermissionGranted() async {
    return await systemPermissions?.mayListApps() ?? true;
  }

  Future<bool> requestInstalledAppsPermission() async {
    return await systemPermissions?.requestListApps() ?? false;
  }

  Future<bool> requestLocalNetworkPermission() async {
    return await systemPermissions?.requestLocalNetwork() ?? true;
  }

  /// Asks only when one of [links] the user just gave is on the local network.
  Future<bool> allowsLocalNetwork(Iterable<String> links) async =>
      !links.any((link) => link.isLocalNetworkUrl) ||
      await ensureLocalNetworkPermission();

  /// Tells the user that it was refused, by [refusal] where the usual does not
  /// fit.
  Future<bool> ensureLocalNetworkPermission({String? refusal}) async {
    final granted = await requestLocalNetworkPermission();
    if (!granted) {
      unawaited(
        _showPermissionDenied(
          refusal ?? currentAppLocalizations.localImportPermissionDenied,
        ),
      );
    }
    return granted;
  }

  Future<void> _showPermissionDenied(String refusal) async {
    final res = await dialogs.showMessage(
      message: TextSpan(text: refusal),
      confirmText: currentAppLocalizations.settings,
    );
    if (res == true) {
      await openAppSettings();
    }
  }

  Future<void> openAppSettings() async {
    await systemPermissions?.openAppSettings();
  }

  Future<void> openCertificateSettings({bool userCredentials = false}) async {
    await androidCertificates?.openSettings(userCredentials);
  }

  /// By the measure the Core on the same system gives of its own process.
  Future<int> readAppMemory() async =>
      await iosProcess?.footprint() ?? ProcessInfo.currentRss;

  Future<void> handleExit([bool needSave = true]) {
    return _exiting ??= _exit(needSave);
  }

  Future<void> _exit(bool needSave) async {
    (Object, StackTrace)? failed;
    Future<void> run(Future<void> Function() step) async {
      try {
        await step();
      } catch (error, stackTrace) {
        failed ??= (error, stackTrace);
      }
    }

    Future<void> release() async {
      await run(() => cleanupExitResources(needSave));
      await run(closeWindow);
      await run(closeCore);
    }

    final mayEnd = beginExit();
    final released = release();
    await run(() => mayEnd);
    await run(exitApplication);
    await released;
    if (failed case (final error, final stackTrace)?) {
      Error.throwWithStackTrace(error, stackTrace);
    }
  }

  @protected
  Future<void> beginExit() => exitHost();

  @protected
  Future<void> cleanupExitResources(bool needSave) async {
    final saveOperation = needSave ? _saveOrTell() : null;
    await Future.wait([?saveOperation, bootGuard.markClosed()]);
  }

  /// Within what the host leaves an exit, as nothing waits for an answer.
  Future<void> _saveOrTell() async {
    if (await saveSettings()) {
      return;
    }
    await dialogs
        .showAlert(
          message: TextSpan(text: currentAppLocalizations.settingsNotSaved),
        )
        .timeout(unsavedNoticeDuration, onTimeout: () {});
  }

  @protected
  Duration get unsavedNoticeDuration => const Duration(seconds: 2);

  Future<bool> saveSettings() async {
    try {
      await savePreferences();
      return true;
    } catch (error) {
      commonPrint.log(
        'Preferences save failed: ${compactError(error)}',
        logLevel: LogLevel.error,
      );
      return false;
    }
  }

  @protected
  Future<void> savePreferences() async {
    await _captureWindow();
    await host.flushSettings();
  }

  /// Before the window hides, as it tells nothing of itself after.
  Future<void> _captureWindow() async {
    final port = windowPort;
    if (port != null) {
      try {
        final current = ref.read(windowSettingProvider);
        final geometry = await port.captureNormalGeometry(current);
        if (geometry != null) {
          ref.read(windowSettingProvider.notifier).value = geometry;
        }
      } catch (error) {
        commonPrint.log(
          'Window geometry capture failed: ${compactError(error)}',
          logLevel: LogLevel.warning,
        );
      }
    }
  }

  @protected
  Future<void> closeWindow() async {
    await windowPort?.close();
  }

  @protected
  Future<void> closeCore() async {
    try {
      await ref.read(usageActionProvider.notifier).storeLast();
    } finally {
      await _core.close();
    }
    commonPrint.log('exit');
  }

  @protected
  Future<void> exitApplication() async {
    await system.exit();
    windowPort?.forceExit();
  }

  Future<void> handleClose([bool exit = true]) async {
    // The tray that would show the window again went with the host.
    if (isHostLost) {
      return handleExit(false);
    }
    if (ref.read(appSettingProvider).minimizeOnExit || !exit) {
      // An exit saves before it closes the window, which comes here again.
      if (system.isDesktop && _exiting == null) {
        await saveSettings();
      }
      await device?.moveToBack();
      await ohosDevice?.moveToBack();
      await windowPort?.hide();
    } else {
      await handleExit();
    }
  }

  Future<void> updateVisible() async {
    await _captureWindow();
    await windowPort?.toggle();
  }

  void setTun(bool enable) => ref
      .read(patchClashConfigProvider.notifier)
      .update((state) => state.copyWith.tun(enable: enable));

  /// For a network just joined, whose address may take a moment to be there.
  Future<void> updateLocalIp() async {
    await Future.delayed(commonDuration);
    await readLocalIp();
  }

  Future<void> readLocalIp() async {
    ref.read(localIpProvider.notifier).value = await getLocalIpAddress(
      tun: ref.read(patchClashConfigProvider).tun.device,
    );
  }
}
