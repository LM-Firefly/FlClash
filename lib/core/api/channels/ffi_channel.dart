import 'dart:ffi';

import 'package:bridge/bridge.dart';

/// Where the functions are that the host reaches a Core in this process by.
typedef ConcordLibrary = CoreFunctions;

ConcordLibrary concordLibraryOf(DynamicLibrary library) {
  int address(String name) => library.lookup<Void>(name).address;
  return CoreFunctions(
    open: address('concord_open_callback'),
    send: address('concord_send'),
    close: address('concord_close'),
  );
}
