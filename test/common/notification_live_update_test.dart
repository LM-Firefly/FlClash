import 'package:fl_clash/common/common.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    notificationLiveUpdate.value = false;
  });

  test(
    'live update defaults off and round-trips through preferences',
    () async {
      await mockPreferences();

      await loadNotificationLiveUpdate();
      expect(notificationLiveUpdate.value, isFalse);

      await setNotificationLiveUpdate(true);
      expect(notificationLiveUpdate.value, isTrue);
      expect(await preferences.getNotificationLiveUpdate(), isTrue);

      notificationLiveUpdate.value = false;
      await loadNotificationLiveUpdate();
      expect(notificationLiveUpdate.value, isTrue);

      await setNotificationLiveUpdate(false);
      expect(await preferences.getNotificationLiveUpdate(), isFalse);
    },
  );
}
