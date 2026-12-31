import 'package:pigeon/pigeon.dart';

@HostApi()
abstract class IosCertificatesApi {
  /// The SHA-256 of the root the system trusts [chain] by, the leaf first, for [host].
  @async
  String? trustedRoot(List<Uint8List> chain, String host);

  /// Completes once the user closes the page.
  @async
  void showPage(String url);

  /// Settings, at this app's page where iOS has one for it.
  @async
  void openSettings();
}

@HostApi()
abstract class IosDeviceApi {
  /// The name in Settings, which is the model's to an app without the entitlement for it, then the model.
  List<String> names();
}

@HostApi()
abstract class IosProcessApi {
  /// The physical footprint of this app's process in bytes, which the system holds its limit against.
  int footprint();
}
