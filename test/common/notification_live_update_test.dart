import 'package:fl_clash/common/common.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    notificationLiveUpdate.enabled.value = false;
  });

  test('live update defaults off and round-trips through preferences', () async {
    await mockPreferences();

    await notificationLiveUpdate.load();
    expect(notificationLiveUpdate.enabled.value, isFalse);

    await notificationLiveUpdate.set(true);
    expect(notificationLiveUpdate.enabled.value, isTrue);
    expect(await preferences.getNotificationLiveUpdate(), isTrue);

    notificationLiveUpdate.enabled.value = false;
    await notificationLiveUpdate.load();
    expect(notificationLiveUpdate.enabled.value, isTrue);

    await notificationLiveUpdate.set(false);
    expect(await preferences.getNotificationLiveUpdate(), isFalse);
  });
}
