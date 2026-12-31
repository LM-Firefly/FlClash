import 'dart:async';
import 'dart:io';

import 'package:fl_clash/bootstrap.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/launch.dart';
import 'package:fl_clash/common/window.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/host/run.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/manager/hotkey_manager.dart';
import 'package:fl_clash/manager/manager.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/ui.dart';
import 'package:fl_clash/views/config/mitm_module_link.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:system/system.dart' show device;

import 'pages/pages.dart';

Widget buildManagerStack({
  required HostKind host,
  required void Function(NetworkState state) onConnectivityChanged,
  Stream<ProcessSignal>? terminateSignals,
  required Widget child,
}) {
  Widget shared(Widget platformApp) => AppStateManager(
    child: CoreManager(
      child: switch (host) {
        HostKind.desktop || HostKind.android => NetworkManager(
          onNetworkChanged: onConnectivityChanged,
          child: platformApp,
        ),
        HostKind.tunnelExtension => platformApp,
      },
    ),
  );
  final platformState = switch (host) {
    HostKind.desktop => WindowManager(
      terminateSignals: terminateSignals,
      child: DesktopManager(
        child: HotKeyManager(
          child: PasswordManager(
            child: shared(switch (window) {
              final window? => LeaveManager(
                shown: window.shown,
                stays: isUnpackedImage(Platform.resolvedExecutable),
                child: WindowHeaderContainer(child: child),
              ),
              _ => WindowHeaderContainer(child: child),
            }),
          ),
        ),
      ),
    ),
    HostKind.android => AndroidManager(child: shared(VpnManager(child: child))),
    HostKind.tunnelExtension => shared(VpnManager(child: child)),
  };
  return AppEnvManager(
    child: LocaleManager(child: ThemeManager(child: platformState)),
  );
}

class Application extends ConsumerStatefulWidget {
  const Application({super.key});

  @override
  ConsumerState<Application> createState() => ApplicationState();
}

class ApplicationState extends ConsumerState<Application> {
  final _floatingKeyboard = ValueNotifier(false);
  late final _moduleLinks = MitmModuleLinks(ref);
  StreamSubscription<bool>? _keyboardChanges;
  // Windows can only watch SIGINT and SIGHUP.
  final _terminateSignals = system.isDesktop && !system.isWindows
      ? ProcessSignal.sigterm.watch()
      : null;

  @override
  void initState() {
    super.initState();
    SystemNavigator.setFrameworkHandlesBack(true);
    _keyboardChanges = device?.floatingKeyboard().listen(
      (floats) => _floatingKeyboard.value = floats,
    );
    WidgetsBinding.instance.addPostFrameCallback((timeStamp) async {
      if (globalState.navigatorKey.currentContext != null) {
        await bootstrap.attach();
      } else {
        exit(0);
      }
      _initLink();
      if (!developerBuild) {
        unawaited(setShortcuts());
      }
    });
  }

  void _initLink() {
    linkManager.initAppLinksListen(
      (url) async {
        unawaited(window?.show());
        final agreed = await dialogs.confirmLink(
          title: currentAppLocalizations.addProfile,
          url: url,
          message: currentAppLocalizations.createProfileFromUrlTip,
        );
        if (!agreed) return;
        unawaited(
          ref.read(profilesActionProvider.notifier).addProfileFromLink(url),
        );
      },
      (url) {
        unawaited(window?.show());
        unawaited(_moduleLinks.install(url));
      },
    );
  }

  void _handleConnectivityChanged(NetworkState state) {
    commonPrint.log(
      'connectivityChanged wifi: ${state.wifi} vpn: ${state.vpn}',
    );
    unawaited(ref.read(systemActionProvider.notifier).updateLocalIp());
  }

  @override
  Widget build(context) {
    return Consumer(
      builder: (_, ref, child) {
        final locale = ref.watch(
          appSettingProvider.select((state) => state.locale),
        );
        final themeProps = ref.watch(themeSettingProvider);
        final textScale = themeProps.textScale;
        final prismApp = PrismApp(
          debugShowCheckedModeBanner: false,
          navigatorKey: globalState.navigatorKey,
          onNavigationNotification: (_) => true,
          localizationsDelegates: const [
            appLocalizationsDelegate,
            AppUiLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
          ],
          builder: (context, child) {
            return buildManagerStack(
              host: system.hostKind,
              onConnectivityChanged: _handleConnectivityChanged,
              terminateSignals: _terminateSignals,
              child: child!,
            );
          },
          title: appTitle(developerBuild: ref.watch(isDeveloperBuildProvider)),
          locale: getLocaleForString(locale),
          supportedLocales: AppLocalizations.supportedLocales,
          themeMode: themeProps.themeMode,
          theme: watchAppTheme(ref, Brightness.light),
          darkTheme: watchAppTheme(ref, Brightness.dark),
          textScale: textScale.enable ? textScale.scale : null,
          minTextScale: minTextScale,
          maxTextScale: maxTextScale,
          liquidGlass: switch (themeProps.liquidGlass) {
            LiquidGlassMode.none => null,
            LiquidGlassMode.ultra => LiquidGlassQuality.ultra,
            LiquidGlassMode.standard => LiquidGlassQuality.standard,
          },
          emojiFont: (family: FontFamily.twEmoji.value, pattern: emojiPattern),
          stackedBanners: !ref.watch(isMobileViewProvider),
          bannerTopInset: ref.watch(overlayTopOffsetProvider),
          remoteFocus: system.isTV,
          floatingKeyboard: _floatingKeyboard,
          onGenerateRoute: (settings) => HomeRoute(
            settings: settings,
            builder: (_) => KeyboardInsetHold(child: child!),
          ),
        );
        final desktopWindow = window;
        return desktopWindow == null
            ? prismApp
            : HiddenWindowFocusGuard(
                shown: desktopWindow.shown,
                child: prismApp,
              );
      },
      child: const HomePage(),
    );
  }

  @override
  void dispose() {
    linkManager.destroy();
    unawaited(_keyboardChanges?.cancel());
    _floatingKeyboard.dispose();
    super.dispose();
  }
}
