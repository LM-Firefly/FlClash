import 'package:fl_clash/host/ip_quality.dart';
import 'package:fl_clash/providers/ip_quality.dart';

const loadingQuality = IpQualityCheck(state: IpQualityCheckStateAsking());
const failedQuality = IpQualityCheck(
  state: IpQualityCheckStateFailed(failures: []),
);

IpQualityCheck foundQuality(IpQuality quality) =>
    IpQualityCheck(quality: quality, state: const IpQualityCheckStateFound());

/// Every address has the [check], and [onRefresh] hears each that is asked again.
final class ShownQuality extends IpQualityState {
  ShownQuality(this.check, {this.onRefresh});

  final IpQualityCheck check;
  final void Function()? onRefresh;

  @override
  IpQualityCheck build(String ip) => check;

  void show(IpQualityCheck check) => state = check;

  @override
  void refresh() => onRefresh?.call();
}
