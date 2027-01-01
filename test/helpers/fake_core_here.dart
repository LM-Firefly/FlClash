import 'dart:async';

import 'package:fl_clash/host/here.dart';

class FakeCoreHere implements CoreHere {
  int attached = 0;
  int restarts = 0;
  Object? error;

  Completer<void>? hold;

  @override
  Future<void> attach() async {
    attached++;
    await hold?.future;
    if (error case final error?) {
      Error.throwWithStackTrace(error, StackTrace.current);
    }
  }

  @override
  Future<void> restart() async => restarts++;
}
