import 'package:pigeon/pigeon.dart';

class DeviceInfo {
  DeviceInfo(this.sdkInt, this.television);

  final int sdkInt;
  final bool television;
}

class LastExit {
  LastExit(this.reason, this.timestamp, this.description);

  final int reason;
  final int timestamp;
  final String? description;
}

/// The lists are JSON text, for an isolate to read.
@HostApi()
abstract class InstalledAppsApi {
  @asyncCallback
  String all();

  @asyncCallback
  String chinese();

  @async
  String iconFile(String packageName);

  @async
  String? label(String packageName);
}

@FlutterApi()
abstract class InstalledAppsListener {
  void changed();
}

enum WifiNamePermission { granted, denied, permanentlyDenied }

@HostApi()
abstract class PermissionsApi {
  @async
  bool mayListApps();

  @async
  bool requestListApps();

  @async
  bool requestLocalNetwork();

  /// The current answer, then one per change.
  Stream<bool> batteryExempt();

  /// Completes once the user leaves the page it opens.
  @async
  void requestBatteryExemption();

  WifiNamePermission wifiName();

  @async
  WifiNamePermission requestWifiName();

  bool openAppSettings();

  /// Where the user lets the app install others.
  bool openInstallSettings();
}

@HostApi()
abstract class DeviceApi {
  @async
  DeviceInfo info();

  @async
  List<String> names();

  @async
  LastExit? lastExit();

  @async
  void extractAsset(String asset, String path);

  void moveToBack();

  void hideFromRecents(bool hidden);

  void setShortcuts(String start, String stop, String toggle);

  /// Whether the keyboard floats over the app, as on a television.
  Stream<bool> floatingKeyboard();
}

class CaLocation {
  CaLocation({
    required this.fingerprint,
    required this.user,
    required this.system,
    required this.rootAvailable,
  });

  final String fingerprint;
  final bool user;
  final bool system;
  final bool rootAvailable;
}

/// Where no root manager took the module, the CA stays until the next restart.
enum RootInstall { installed, untilReboot, denied }

enum UserInstall { prompted, saved, unavailable }

@HostApi()
abstract class AndroidCertificatesApi {
  @async
  CaLocation locate(Uint8List der);

  @async
  RootInstall installAsRoot(Uint8List der);

  /// Saves it to Downloads where Android no longer takes a CA from an app.
  @async
  UserInstall installForUser(Uint8List der, String name, String fileName);

  @async
  bool removeAsRoot(Uint8List der);

  @async
  bool hasRootAccess();

  bool openSettings(bool userCredentials);
}
