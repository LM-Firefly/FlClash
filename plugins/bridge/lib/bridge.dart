library;

import 'src/rust/frb_generated.dart';

export 'src/rust/api/app_icon.dart';
export 'src/rust/api/charset.dart';
export 'src/rust/api/compose.dart';
export 'src/rust/api/crypt.dart';
export 'src/rust/api/device.dart';
export 'src/rust/api/fonts.dart';
export 'src/rust/api/host.dart';
export 'src/rust/api/launch.dart';
export 'src/rust/frb_generated.dart' show RustLib, RustLibApi;

bool get isRustLibInitialized => RustLib.instance.initialized;
