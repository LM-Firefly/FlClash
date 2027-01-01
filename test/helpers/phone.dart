import 'package:fl_clash/common/system.dart';
import 'package:flutter_test/flutter_test.dart';

/// Until the test, or the group whose `setUpAll` calls it, is over.
void runAsPhone() {
  final kind = system.hostKind;
  addTearDown(() => system.hostKind = kind);
  system.hostKind = HostKind.android;
}
