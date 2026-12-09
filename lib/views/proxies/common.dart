import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/typography.dart';

const proxyGridSpacing = 8.0;

double get listHeaderHeight {
  final measure = globalState.measure;
  return 20 +
      measure.textHeight(AppTextStyle.callout) +
      2 +
      measure.textHeight(AppTextStyle.caption1) +
      2;
}

double getItemHeight(ProxyCardType proxyCardType) {
  final measure = globalState.measure;
  final baseHeight =
      16 +
      measure.textHeight(AppTextStyle.subheadline) * 2 +
      measure.textHeight(AppTextStyle.footnote) +
      8 +
      4;
  return switch (proxyCardType) {
    ProxyCardType.loose =>
      baseHeight + measure.textHeight(AppTextStyle.footnote) + 6,
    ProxyCardType.standard => baseHeight,
    ProxyCardType.compact =>
      baseHeight - measure.textHeight(AppTextStyle.subheadline),
  };
}

double getRowExtent(ProxyCardType proxyCardType) =>
    getItemHeight(proxyCardType) + proxyGridSpacing;

class GroupOffsets {
  const GroupOffsets(this.groups, this.offsets);

  static const empty = GroupOffsets(<Group>[], <double>[]);

  final List<Group> groups;
  final List<double> offsets;

  bool get isEmpty => offsets.isEmpty;

  double offsetOf(String groupName) {
    final index = groups.indexWhere((group) => group.name == groupName);
    if (index < 0 || index >= offsets.length) {
      return 0;
    }
    return offsets[index];
  }
}

double? selectedRowOffset({
  required List<Proxy> proxies,
  required String? selectedProxyName,
  required int columns,
  required double rowExtent,
}) {
  if (selectedProxyName == null) {
    return null;
  }
  final index = proxyIndexOf(proxies, selectedProxyName);
  if (index < 0) {
    return null;
  }
  return (index ~/ columns) * rowExtent;
}

/// Finds a card keyed `ValueKey(proxy.name)` in [proxies] once a refresh
/// moved it, so its element is kept rather than built again.
ChildIndexGetter proxyIndexFinder(List<Proxy> proxies) {
  return (key) {
    if (key case ValueKey<String>(:final value)) {
      final index = proxyIndexOf(proxies, value);
      return index >= 0 ? index : null;
    }
    return null;
  };
}

void scrollToMakeVisible(
  ScrollController controller, {
  required double containerHeight,
  required double pixels,
  required double start,
  required double end,
  double padding = 24,
}) {
  final visibleStart = pixels;
  final visibleEnd = pixels + containerHeight;

  final isElementVisible = start >= visibleStart && end <= visibleEnd;
  if (isElementVisible) {
    return;
  }

  double targetScrollOffset;

  if (end <= visibleStart) {
    targetScrollOffset = start;
  } else if (start >= visibleEnd) {
    targetScrollOffset = end - containerHeight + padding;
  } else {
    final visibleTopPart = end - visibleStart;
    final visibleBottomPart = visibleEnd - start;
    if (visibleTopPart.abs() >= visibleBottomPart.abs()) {
      targetScrollOffset = end - containerHeight + padding;
    } else {
      targetScrollOffset = start;
    }
  }

  targetScrollOffset = targetScrollOffset.clamp(
    controller.position.minScrollExtent,
    controller.position.maxScrollExtent,
  );

  controller.jumpTo(targetScrollOffset);
}

const _revealFrameLimit = 120;

/// Calls [scroll] once the controller's extent held still for a frame, so a
/// page still mounting or a group still unfolding is at its final size.
void scrollWhenSettled({
  required ScrollController? Function() controllerOf,
  required VoidCallback scroll,
  required VoidCallback done,
  double? extent,
  int framesLeft = _revealFrameLimit,
}) {
  WidgetsBinding.instance
    ..addPostFrameCallback((_) {
      final controller = controllerOf();
      if (controller == null) {
        done();
        return;
      }
      final current = controller.hasClients
          ? controller.position.maxScrollExtent
          : null;
      if (current != null && current == extent) {
        scroll();
        done();
        return;
      }
      if (framesLeft == 0) {
        done();
        return;
      }
      scrollWhenSettled(
        controllerOf: controllerOf,
        scroll: scroll,
        done: done,
        extent: current,
        framesLeft: framesLeft - 1,
      );
    })
    ..ensureVisualUpdate();
}

void animateScrollTo(ScrollController controller, double offset) {
  if (!controller.hasClients) {
    return;
  }
  final position = controller.position;
  controller.animateTo(
    offset.clamp(position.minScrollExtent, position.maxScrollExtent),
    duration: const Duration(milliseconds: 300),
    curve: Curves.easeOutCubic,
  );
}
