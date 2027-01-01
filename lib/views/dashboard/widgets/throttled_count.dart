import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Follows a counter the Core moves per event, at the cadence the feed's own
/// list repaints at.
class ThrottledCount extends ConsumerStatefulWidget {
  const ThrottledCount({
    super.key,
    required this.provider,
    required this.builder,
  });

  final ProviderListenable<int> provider;
  final Widget Function(BuildContext context, int count) builder;

  @override
  ConsumerState<ThrottledCount> createState() => _ThrottledCountState();
}

class _ThrottledCountState extends ConsumerState<ThrottledCount>
    with RouteMotionHoldMixin<ThrottledCount>, LivePageMixin<ThrottledCount> {
  late var _count = ref.read(widget.provider);

  @override
  void initState() {
    super.initState();
    ref.listenManual(widget.provider, (_, _) => live.changed());
  }

  @override
  void takeLatest() => _count = ref.read(widget.provider);

  @override
  Widget build(BuildContext context) => widget.builder(context, _count);
}
