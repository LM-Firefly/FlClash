import 'dart:io';

import 'generated/android.g.dart';

export 'generated/android.g.dart'
    show
        DeviceApi,
        DeviceInfo,
        InstalledAppsApi,
        LastExit,
        PermissionsApi,
        WifiNamePermission;

final installedApps = Platform.isAndroid ? InstalledAppsApi() : null;
final systemPermissions = Platform.isAndroid ? PermissionsApi() : null;
final device = Platform.isAndroid ? DeviceApi() : null;

/// An event as an app is installed, updated or removed.
Stream<void> installedAppsChanges() => Stream.multi((controller) {
  InstalledAppsListener.setUp(_Listener(() => controller.add(null)));
  controller.onCancel = () => InstalledAppsListener.setUp(null);
});

class _Listener implements InstalledAppsListener {
  const _Listener(this._add);

  final void Function() _add;

  @override
  void changed() => _add();
}
