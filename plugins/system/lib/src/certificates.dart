import 'dart:io';

import 'generated/android.g.dart';
import 'generated/ios.g.dart';
import 'generated/ohos.g.dart';

export 'generated/android.g.dart'
    show AndroidCertificatesApi, CaLocation, RootInstall, UserInstall;
export 'generated/ios.g.dart' show IosCertificatesApi;
export 'generated/ohos.g.dart' show OhosCertificatesApi;

final androidCertificates = Platform.isAndroid
    ? AndroidCertificatesApi()
    : null;
final iosCertificates = Platform.isIOS ? IosCertificatesApi() : null;
final ohosCertificates = Platform.operatingSystem == 'ohos'
    ? OhosCertificatesApi()
    : null;
