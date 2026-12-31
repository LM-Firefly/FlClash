import 'dart:async';
import 'dart:io';

import 'package:bridge/bridge.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/pages/error.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:system/system.dart' show device;

import 'application.dart';
import 'bootstrap.dart';
import 'providers/app_data.dart';
import 'common/common.dart';
import 'common/window.dart';
import 'core/tunnel/core_tunnel.dart';
import 'core/tunnel/ios.dart';
import 'core/tunnel/ohos.dart';
import 'host/app_host.dart';
import 'host/host_channel.dart';
import 'manager/held_escape_guard.dart';

void main(List<String> arguments) {
  runZonedGuarded(
    () async {
      WidgetsFlutterBinding.ensureInitialized();
      if (Platform.isIOS) {
        useTunnelPlatform(const IosTunnelPlatform());
      } else if (system.isOhos) {
        useTunnelPlatform(const OhosTunnelPlatform());
      }
      FlutterError.onError = (details) {
        Future.microtask(() {
          commonPrint.log(
            'exception: ${details.exception} stack: ${details.stack}',
            logLevel: LogLevel.warning,
          );
        });
      };
      try {
        await RustLib.init();
        final isPlaced = window?.isBlank ?? false;
        final version = await system.init(() => device!.info());
        final container = await bootstrap.init(version, arguments);
        runApp(guardedRoot(buildAppRoot(container, isPlaced: isPlaced)));
      } catch (e, s) {
        final keepsProfiles = areSettingsDamaged(e) ? await hasDatabase : null;
        runApp(guardedRoot(initFailureApp(e, s, keepsProfiles)));
        unawaited(window?.showBeforeInit(onExit: _exitAfterInitFailure));
      }
    },
    (error, stack) {
      FlutterError.reportError(
        FlutterErrorDetails(exception: error, stack: stack),
      );
    },
  );
}

@visibleForTesting
Widget guardedRoot(Widget app) => HeldEscapeGuard(child: app);

@visibleForTesting
Widget buildAppRoot(ProviderContainer container, {bool isPlaced = false}) {
  if (isPlaced ||
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS) {
    final dispatcher = WidgetsBinding.instance.platformDispatcher;
    final view = dispatcher.implicitView ?? dispatcher.views.firstOrNull;
    if (view != null &&
        view.devicePixelRatio > 0 &&
        !view.physicalSize.isEmpty) {
      container.read(viewSizeProvider.notifier).value =
          view.physicalSize / view.devicePixelRatio;
    }
  }
  return UncontrolledProviderScope(
    container: container,
    child: const Application(),
  );
}

@visibleForTesting
Widget initFailureApp(Object error, StackTrace stack, [bool? keepsProfiles]) {
  commonPrint.log(
    'Startup failed: ${startupErrorText(error)}\n$stack',
    logLevel: LogLevel.error,
  );
  return InitErrorApp(
    error: error,
    stack: stack,
    resetKeepsProfiles: keepsProfiles,
    onResetSettings: resetSettings,
    onClearData: clearAppData,
    onExit: _exitAfterInitFailure,
  );
}

Future<void> _exitAfterInitFailure() async {
  try {
    await Future.wait([
      exitHost(),
      releaseHost(),
    ]).timeout(const Duration(seconds: 5));
  } catch (error) {
    commonPrint.log('The host did not quit: $error', logLevel: LogLevel.error);
  }
  await system.exit();
  window?.forceExit();
}
