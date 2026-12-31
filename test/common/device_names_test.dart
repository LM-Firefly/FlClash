import 'package:fl_clash/common/device_names.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:system/system.dart';

void main() {
  test('names a desktop after the first label of its host name', () {
    expect(hostDeviceNames('Johns-MacBook-Pro.fritz.box'), [
      'Johns-MacBook-Pro',
    ]);
  });

  test('an iPhone has the names its system gives it', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    const names = ['My iPhone', 'iPhone'];
    const channel = BasicMessageChannel<Object?>(
      'dev.flutter.pigeon.system.IosDeviceApi.names',
      IosDeviceApi.pigeonChannelCodec,
    );
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockDecodedMessageHandler(channel, (_) async => [names]);
    addTearDown(() => messenger.setMockDecodedMessageHandler(channel, null));

    expect(await phoneDeviceNames(IosDeviceApi().names), names);
  });

  test('a phone that cannot read its name has none', () async {
    final names = await phoneDeviceNames(
      () async => throw PlatformException(code: 'unavailable'),
    );

    expect(names, isEmpty);
  });
}
