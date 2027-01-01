import 'package:fl_clash/common/transparent_ports.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('follow what each platform can open', () {
    expect(transparentPortsOf('linux'), (redir: true, tproxy: true));
    expect(transparentPortsOf('android'), (redir: true, tproxy: true));
    expect(transparentPortsOf('macos'), (redir: true, tproxy: false));
    expect(transparentPortsOf('windows'), (redir: false, tproxy: false));
    expect(transparentPortsOf('ios'), (redir: false, tproxy: false));
    expect(transparentPortsOf('ohos'), (redir: false, tproxy: false));
  });
}
