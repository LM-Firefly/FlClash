import 'package:flutter_test/flutter_test.dart';
import 'package:system/src/generated/links.g.dart';
import 'package:system/system.dart';

const _codec = LinksApi.pigeonChannelCodec;
const _take = 'dev.flutter.pigeon.system.LinksApi.take';
const _opened = 'dev.flutter.pigeon.system.LinksListener.opened';

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;

  tearDown(() => messenger.setMockMessageHandler(_take, null));

  Future<Object?> push(String link) async {
    Object? answer;
    await messenger.handlePlatformMessage(
      _opened,
      _codec.encodeMessage([link]),
      (reply) => answer = _codec.decodeMessage(reply),
    );
    return answer;
  }

  test('delivers the held links, then those that come later', () async {
    messenger.setMockMessageHandler(
      _take,
      (_) async => _codec.encodeMessage([
        ['clash://a'],
      ]),
    );
    final links = <String>[];
    final subscription = openedLinks().listen((link) => links.add('$link'));
    await pumpEventQueue();

    expect(await push('clash://b'), isEmpty);
    expect(links, ['clash://a', 'clash://b']);

    await subscription.cancel();
    expect(await push('clash://c'), isNull);
  });
}
