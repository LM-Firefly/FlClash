import 'package:fl_clash/common/installed_apps.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:system/system.dart';

class _Apps extends Fake implements InstalledAppsApi {
  @override
  Future<String> all() async =>
      '[{"packageName":"com.a","label":"A","system":false,"internet":true,'
      '"lastUpdateTime":1}]';

  @override
  Future<String> chinese() async => '["com.a","com.b"]';
}

void main() {
  test('reads the apps Android lists as text', () async {
    expect(await readInstalledApps(_Apps()), [
      const Package(
        packageName: 'com.a',
        label: 'A',
        system: false,
        internet: true,
        lastUpdateTime: 1,
      ),
    ]);
    expect(await readChineseApps(_Apps()), ['com.a', 'com.b']);
  });
}
