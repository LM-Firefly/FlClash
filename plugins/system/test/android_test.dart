import 'package:flutter_test/flutter_test.dart';
import 'package:system/src/generated/android.g.dart';
import 'package:system/system.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('reports each change of the installed apps while listened to', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    Future<bool> change() async {
      final reply = await messenger.handlePlatformMessage(
        'dev.flutter.pigeon.system.InstalledAppsListener.changed',
        InstalledAppsListener.pigeonChannelCodec.encodeMessage(<Object?>[]),
        null,
      );
      return reply != null;
    }

    var changes = 0;
    final subscription = installedAppsChanges().listen((_) => changes++);
    expect(await change(), isTrue);
    await pumpEventQueue();
    expect(changes, 1);

    await subscription.cancel();
    expect(await change(), isFalse);
    expect(changes, 1);
  });
}
