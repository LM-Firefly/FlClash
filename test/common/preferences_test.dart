import 'package:fl_clash/common/boot_record.dart';
import 'package:fl_clash/common/constant.dart';
import 'package:fl_clash/common/preferences.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late SharedPreferences store;

  setUp(() async {
    await mockPreferences();
    store = await SharedPreferences.getInstance();
  });

  group('the settings of the host', () {
    test('are read as they are, without what belongs to others', () async {
      await store.setString('config', '{oops');
      await store.setInt('version', 1);
      await store.setString(bootRecordKey, '{}');

      expect(await preferences.hosted(), {'config': '{oops', 'version': 1});
    });

    test('are not said to be none where they cannot be read', () async {
      await mockUnreadablePreferences();

      expect(await preferences.hosted(), isNull);
      await expectLater(preferences.clearHosted(), throwsStateError);
    });

    test('are cleared alone', () async {
      await store.setString(bootRecordKey, '{}');
      await store.setString('config', '{}');

      await preferences.clearHosted();

      expect(store.getKeys(), {bootRecordKey});
    });
  });

  test('clearPreferences empties every stored key', () async {
    await store.setString(bootRecordKey, '{}');
    await store.setInt('version', 9);

    await preferences.clearPreferences();

    expect(store.getKeys(), isEmpty);
  });

  group('boot record', () {
    test('getBootRecord returns null when nothing is stored', () async {
      expect(await preferences.getBootRecord(), isNull);
    });

    test('saveBootRecord then getBootRecord round-trips the record', () async {
      const record = BootRecord(
        stage: BootStage.starting,
        profileId: 5,
        startedAt: 111,
        failureCount: 1,
        lastFailedProfileId: 4,
        handledExitAt: 99,
      );

      await preferences.saveBootRecord(record);

      expect(await preferences.getBootRecord(), record);
    });

    test('getBootRecord survives a corrupt entry', () async {
      await store.setString(bootRecordKey, 'not json');

      expect(await preferences.getBootRecord(), isNull);
    });
  });
}
