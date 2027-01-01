import 'dart:async';
import 'dart:io';

import 'package:bridge/bridge.dart' show startedAtLogin;
import 'package:fl_clash/common/boot_guard.dart';
import 'package:fl_clash/common/boot_record.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/window.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/host/app_host.dart';
import 'package:fl_clash/host/device.dart';
import 'package:fl_clash/host/host_channel.dart';
import 'package:fl_clash/host/icon_cache.dart';
import 'package:fl_clash/host/settings.dart';
import 'package:fl_clash/host/window_requests.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/pages/error.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/disclaimer.dart';
import 'package:fl_clash/views/navigation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';
import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

class Bootstrap {
  static Bootstrap? _instance;

  Bootstrap._internal();

  factory Bootstrap() {
    _instance ??= Bootstrap._internal();
    return _instance!;
  }

  BootDecision _bootDecision = const BootDecision();
  bool _atLogin = false;

  Future<ProviderContainer> init(int version, List<String> arguments) async {
    _atLogin = arguments.contains(atLoginArgument);
    globalState.appEnv = const String.fromEnvironment(
      'APP_ENV',
      defaultValue: 'pre',
    );
    windowPort = window;
    navigationPort = navigation;
    final dynamicColor = await _initDynamicColor();
    return _initData(version, dynamicColor);
  }

  Future<DynamicColorSeeds> _initDynamicColor() async {
    ({Color light, Color dark})? systemSeeds;
    Color? accentColor;
    try {
      systemSeeds = await DynamicColorPlugin.getSystemSeeds();
    } catch (error) {
      commonPrint.log(
        'Failed to get core palette: $error',
        logLevel: LogLevel.warning,
      );
    }
    try {
      accentColor = await DynamicColorPlugin.getAccentColor();
    } catch (error) {
      commonPrint.log(
        'Failed to get accent color: $error',
        logLevel: LogLevel.warning,
      );
    }
    return (
      lightSeed: systemSeeds?.light,
      darkSeed: systemSeeds?.dark,
      accentColor: accentColor ?? const Color(defaultPrimaryColor),
    );
  }

  /// The host gives up what it copies once this process is gone.
  void _showCopying() {
    runApp(CopyingApp(onExit: () => exit(0)));
    unawaited(window?.showBeforeInit(onExit: () async => exit(0)));
  }

  Future<ProviderContainer> _initData(
    int version,
    DynamicColorSeeds dynamicColor,
  ) async {
    globalState.packageInfo = await PackageInfo.fromPlatform();
    await startHost(
      version: globalState.packageInfo.version,
      core: await readCoreDevice(
        userAgent: globalState.packageInfo.ua,
        packageName: globalState.packageInfo.packageName,
        systemVersion: version,
      ),
      onCopies: _showCopying,
    );
    await host.open();
    if (system.isDesktop) {
      left = await host.client.send(HostApi.uiTake());
    }
    final currentProfile = host.cache.of(currentProfileTopic).value;
    _bootDecision = await bootGuard.evaluate(profileId: currentProfile);
    if (_bootDecision.recovery == BootRecovery.clearProfile) {
      await host.set(currentProfileTopic, currentProfile, null);
      await host.flushSettings();
    }
    await loadNotificationLiveUpdate();
    final brightness =
        WidgetsBinding.instance.platformDispatcher.platformBrightness;
    final container = ProviderContainer(
      overrides: [
        currentPageLabelProvider.overrideWithBuild((_, _) => left.label),
        systemBrightnessProvider.overrideWithBuild((_, _) => brightness),
        versionProvider.overrideWithBuild((_, _) => version),
      ],
    );
    globalState.container = container;
    container
        .read(keptScrollsProvider)
        .offsets
        .addAll(left.shown?.scrolls ?? const {});
    container
        .read(dynamicColorProvider.notifier)
        .seed(
          lightSeed: dynamicColor.lightSeed,
          darkSeed: dynamicColor.darkSeed,
          accentColor: dynamicColor.accentColor,
        );
    final profiles = container.read(profilesProvider);
    if (profiles.indexed.any((item) => item.$2.order != item.$1)) {
      container.read(profilesProvider.notifier).reorder(profiles);
    }
    loadAppLocalizations(
      getLocaleForString(container.read(appSettingProvider).locale) ??
          WidgetsBinding.instance.platformDispatcher.locale,
    );
    await window?.init(version, container.read(windowSettingProvider));
    if (system.isMobile) {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
    return container;
  }

  Future<void> attach() async {
    if (globalState.isAttach == true) {
      return;
    }
    await _initApp();
    globalState.isAttach = true;
  }

  ProviderContainer get _container => globalState.container;

  Future<void> _initApp() async {
    unawaited(deleteFormerIconCache());
    final updates = _container.read(updateActionProvider.notifier);
    updates.follow();
    if (left.first) {
      unawaited(updates.checkUpdate());
    }
    if (system.isDesktop) {
      _container.read(themeActionProvider.notifier).keepPageColors();
    }
    // The system tells the app of macOS only once it has launched.
    final atLogin = _atLogin || system.isMacOS && await startedAtLogin();
    if (atLogin && _container.read(appSettingProvider).silentLaunch) {
      unawaited(window?.hide());
    } else {
      unawaited(window?.show());
    }
    if (!await _handlerDisclaimer()) {
      return;
    }
    await _showCrashRecoveryTip();
    if (host.cache.of(portResetTopic).value case final value? when left.first) {
      dialogs.showMixedPortReset(
        value,
        _container.read(patchClashConfigProvider).mixedPort,
      );
    }
    if (host.cache.of(unsavedTopic).value != null) {
      dialogs.showSettingsNotSaved();
    }
    logPort = globalState.addLog;
    try {
      await globalState.safeRun(CoreController.prepareHome);
      _container.read(runClockProvider.notifier).follow();
      await _container
          .read(setupActionProvider.notifier)
          .begin(afterCrash: _bootDecision.isDegraded);
    } finally {
      // The screens hold their loading state until this, failed start or not.
      _container.read(initProvider.notifier).value = true;
    }
    await bootGuard.markRunning();
    unawaited(_container.read(locationPermissionsProvider.notifier).refresh());
  }

  Future<void> _showCrashRecoveryTip() async {
    switch (_bootDecision.recovery) {
      case BootRecovery.none:
        return;
      case BootRecovery.skipAutoSetup:
        await dialogs.showAlert(
          title: currentAppLocalizations.launchInterrupted,
          dismissible: false,
          message: TextSpan(text: currentAppLocalizations.launchInterruptedTip),
        );
      case BootRecovery.clearProfile:
        await dialogs.showAlert(
          title: currentAppLocalizations.crashDetected,
          dismissible: false,
          message: TextSpan(
            text: currentAppLocalizations.crashDetectedTip(_failedProfileLabel),
          ),
        );
    }
  }

  String get _failedProfileLabel {
    final profileId = _bootDecision.failedProfileId;
    if (profileId == null) {
      return '';
    }
    final profile = _container.read(profilesProvider).getProfile(profileId);
    return profile?.label.takeFirstValid(['$profileId']) ?? '$profileId';
  }

  /// Unattended desktop installs, such as a container nobody watches, accept
  /// up front: the core only starts after the disclaimer is accepted.
  bool get _isDisclaimerAcceptedByEnvironment =>
      system.isDesktop &&
      Platform.environment['FLCLASH_ACCEPT_DISCLAIMER'] == '1';

  /// Android's exit only finishes the activity, so Dart keeps running after
  /// [SystemAction.handleExit] returns and must not go on to start the app.
  Future<bool> _handlerDisclaimer() async {
    final acceptedVersion = _container.read(
      appSettingProvider.select((state) => state.acceptedDisclaimerVersion),
    );
    if (acceptedVersion >= disclaimerVersion) {
      return true;
    }
    final isDisclaimerAccepted =
        _isDisclaimerAcceptedByEnvironment || await requestDisclaimerConsent();
    if (!isDisclaimerAccepted) {
      await _container.read(systemActionProvider.notifier).handleExit();
      return false;
    }
    _container
        .read(appSettingProvider.notifier)
        .update(
          (state) =>
              state.copyWith(acceptedDisclaimerVersion: disclaimerVersion),
        );
    return true;
  }
}

final bootstrap = Bootstrap();
