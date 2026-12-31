import 'package:fl_clash/models/usage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the proxied percent rounds a half up and is 0 for nothing', () {
    expect(const UsageSum(proxyUp: 29, directUp: 171).proxyPercent, 15);
    expect(const UsageSum(proxyUp: 1, directUp: 2).proxyPercent, 33);
    expect(const UsageSum(proxyDown: 2, directDown: 1).proxyPercent, 67);
    expect(const UsageSum().proxyPercent, 0);
  });
}
