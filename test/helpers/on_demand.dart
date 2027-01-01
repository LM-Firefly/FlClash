import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

OnDemand pausedIn(List<String> ssids) => OnDemand(
  enable: true,
  networks: [
    for (final ssid in ssids)
      OnDemandNetwork(ssid: ssid, action: OnDemandAction.pause),
  ],
);

void pauseIn(ProviderContainer container, List<String> ssids) =>
    container.read(onDemandSettingProvider.notifier).value = pausedIn(ssids);
