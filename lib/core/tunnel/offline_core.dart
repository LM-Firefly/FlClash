import 'dart:ffi';
import 'dart:isolate';

import 'package:fl_clash/core/api/channels/ffi_channel.dart';

/// Starting builds the Core's runtime, which is kept off the UI isolate. Both
/// arguments cross to another one, so they must be top-level or static.
Future<ConcordLibrary> startOfflineLibrary(
  DynamicLibrary Function() open,
  int Function(DynamicLibrary library) start,
) async {
  final started = await Isolate.run(() => start(open()));
  if (started != 0) {
    throw StateError('The Core did not start in the app: $started');
  }
  return concordLibraryOf(open());
}
