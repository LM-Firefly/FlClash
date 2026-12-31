import 'package:pigeon/pigeon.dart';

@HostApi()
abstract class OhosCertificatesApi {
  /// `trusted`, `disabled` or `absent`, for the certificate with this SHA-256.
  String stateOf(String fingerprint);

  void openInstallPage();

  void openTrustedPage();
}

@HostApi()
abstract class OhosDeviceApi {
  void moveToBack();
}
