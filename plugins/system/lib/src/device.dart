import 'dart:io';

import 'generated/ios.g.dart';
import 'generated/ohos.g.dart';

export 'generated/ios.g.dart' show IosDeviceApi;
export 'generated/ohos.g.dart' show OhosDeviceApi;

final iosDevice = Platform.isIOS ? IosDeviceApi() : null;
final ohosDevice = Platform.operatingSystem == 'ohos' ? OhosDeviceApi() : null;
