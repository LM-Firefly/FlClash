import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/launch.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/host/app_host.dart';
import 'package:fl_clash/host/service.dart';
import 'package:fl_clash/host/window_requests.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:system/system.dart';

class AndroidManager extends ConsumerStatefulWidget {
  final Widget child;

  const AndroidManager({super.key, required this.child});

  @override
  ConsumerState<AndroidManager> createState() => _AndroidContainerState();
}

class _AndroidContainerState extends ConsumerState<AndroidManager> {
  late final StreamSubscription<void> _appChanges;

  @override
  void initState() {
    super.initState();
    ref.listenManual(appSettingProvider.select((state) => state.hidden), (
      prev,
      next,
    ) {
      device?.hideFromRecents(next);
    }, fireImmediately: true);
    ref.listenManual(loadedLocaleProvider, (prev, next) {
      if (prev != null && prev != next && !developerBuild) {
        setShortcuts();
      }
      if (next != null) {
        host.client.showLanguage(next).onError<Object>((error, _) {
          commonPrint.log(
            'The service keeps its language: ${compactError(error)}',
            logLevel: LogLevel.warning,
          );
        });
      }
    }, fireImmediately: true);
    _appChanges = installedAppsChanges().listen((_) => _reloadPackages());
    notificationLiveUpdate.addListener(_applyNotificationLiveUpdate);
    _applyNotificationLiveUpdate();
  }

  void _applyNotificationLiveUpdate() {
    service
        ?.setNotificationLiveUpdate(notificationLiveUpdate.value)
        .then(
          (_) {},
          onError: (Object error) => commonPrint.log(
            'notification live update not switched: ${compactError(error)}',
            logLevel: LogLevel.warning,
          ),
        );
  }

  /// A reload reads every installed app's label, and a round of store updates
  /// reports each app on its own.
  void _reloadPackages() {
    debouncer.call(FunctionTag.reloadPackages, () async {
      if (mounted && ref.read(packagesProvider).isNotEmpty) {
        await ref.read(systemActionProvider.notifier).getPackages();
      }
    }, duration: const Duration(seconds: 2));
  }

  @override
  void dispose() {
    debouncer.cancel(FunctionTag.reloadPackages);
    notificationLiveUpdate.removeListener(_applyNotificationLiveUpdate);
    unawaited(_appChanges.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return widget.child;
  }
}
