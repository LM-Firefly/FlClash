import 'package:fl_clash/common/common.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final isOhos in [true, false]) {
    test('a page ${isOhos ? 'leaves' : 'may stay in'} the app '
        '${isOhos ? 'on HarmonyOS' : 'elsewhere'}', () async {
      const channel = MethodChannel('plugins.flutter.io/url_launcher');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      Object? inApp;
      messenger.setMockMethodCallHandler(channel, (call) async {
        inApp = (call.arguments as Map)['useSafariVC'];
        return true;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      await openWebPage(Uri.parse('https://example.com'), isOhos: isOhos);

      expect(inApp, !isOhos);
    });
  }
}
