import 'package:fl_clash/providers/providers.dart';

/// Stands in for the system's answer to the local network permission.
class LocalNetworkSystemAction extends SystemAction {
  LocalNetworkSystemAction(this.events, {required this.granted});

  final List<String> events;
  final bool granted;

  @override
  Future<bool> requestLocalNetworkPermission() async {
    events.add('ask');
    return granted;
  }

  @override
  Future<void> openAppSettings() async {
    events.add('settings');
  }
}
