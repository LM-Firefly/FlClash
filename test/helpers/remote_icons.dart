import 'package:fl_clash/widgets/icon.dart';
import 'package:flutter_test/flutter_test.dart';

/// Shows every remote icon as one that did not load, without asking the host.
void withoutRemoteIcons() {
  setUp(() => readRemoteIcon = (_) => const Stream.empty());
  tearDown(() => readRemoteIcon = null);
}
