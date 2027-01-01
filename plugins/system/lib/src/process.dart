import 'dart:io';

import 'generated/ios.g.dart';

final iosProcess = Platform.isIOS ? IosProcessApi() : null;
