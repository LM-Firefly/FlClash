import 'dart:async';

import 'package:fl_clash/common/constant.dart';
import 'package:fl_clash/widgets/active_polling.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/route_motion_hold.dart';

abstract class LiveConsumerWidget extends ConsumerStatefulWidget {
  const LiveConsumerWidget({super.key});

  Widget build(BuildContext context, WidgetRef ref);

  @override
  ConsumerState<LiveConsumerWidget> createState() => _LiveConsumerState();
}

class _LiveConsumerState extends ConsumerState<LiveConsumerWidget>
    with RouteMotionHoldMixin<LiveConsumerWidget> {
  Widget? _shown;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (isPageActiveOf(context)) {
      _shown = null;
    }
  }

  @override
  void didUpdateWidget(covariant LiveConsumerWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    _shown = null;
  }

  @override
  Widget build(BuildContext context) {
    // Built even when held: a provider left unwatched would be let go.
    final latest = widget.build(context, ref);
    if (_shown case final shown? when holdsUpdates) {
      updateWhenRouteSettled(() => setState(() => _shown = null));
      return shown;
    }
    return _shown = latest;
  }
}

/// Shows what [changed] at most once every [renderThrottleDuration], once its
/// page is still, and leaves it to [catchUp] while it [rests].
class LiveContent {
  LiveContent({required this.hold, required this.rests, required this.show});

  final void Function(VoidCallback update, {Object key}) hold;
  final bool Function() rests;
  final VoidCallback show;

  Timer? _due;
  var _behind = false;

  bool get isBehind => _behind;

  void changed() {
    _behind = true;
    if (rests()) {
      return;
    }
    _due ??= Timer(renderThrottleDuration, () {
      _due = null;
      showWhenStill();
    });
  }

  void showWhenStill() {
    _behind = true;
    if (!rests()) {
      hold(catchUp, key: this);
    }
  }

  void catchUp() {
    if (!_behind || rests()) {
      return;
    }
    _due?.cancel();
    _due = null;
    show();
    _behind = false;
  }

  void refresh() {
    _behind = true;
    catchUp();
  }

  void dispose() => _due?.cancel();
}

mixin LivePageMixin<T extends StatefulWidget> on RouteMotionHoldMixin<T> {
  late final live = LiveContent(
    hold: updateWhenRouteSettled,
    rests: () => !_onView,
    show: () => setState(takeLatest),
  );
  var _onView = true;

  @protected
  void takeLatest();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final onView = isPageActiveOf(context);
    final returns = onView && !_onView;
    _onView = onView;
    if (returns) {
      live.refresh();
    }
  }

  // A card can stay out across timer ticks, when reading a provider throws.
  @override
  void deactivate() {
    _onView = false;
    super.deactivate();
  }

  @override
  void dispose() {
    live.dispose();
    super.dispose();
  }
}
