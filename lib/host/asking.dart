import 'package:fl_clash/common/app_ports.dart';

import 'app_host.dart';
import 'host_client.dart';

const _untilUserAnswers = Duration(days: 1);

/// The system asks the user in the host's name, which is behind this window
/// unless the window lets it come forward.
Future<T> sendAsking<T>(HostCall<T> call) async {
  await windowPort?.yieldForeground();
  return host.client.send(call, timeout: _untilUserAnswers);
}
