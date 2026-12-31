import 'dart:io';

import 'package:bridge/bridge.dart' as bridge;

enum SmartAppControlState { off, on, evaluation, unknown }

typedef SmartAppControlStateReader = SmartAppControlState Function();

/// Swapped out by tests; the real reader needs a Windows registry.
SmartAppControlStateReader smartAppControlStateReader =
    readSmartAppControlState;

SmartAppControlState readSmartAppControlState() {
  if (!Platform.isWindows) {
    return SmartAppControlState.unknown;
  }
  return switch (bridge.readLocalMachineDword(
    key: r'SYSTEM\CurrentControlSet\Control\CI\Policy',
    value: 'VerifiedAndReputablePolicyState',
  )) {
    0 => SmartAppControlState.off,
    1 => SmartAppControlState.on,
    2 => SmartAppControlState.evaluation,
    _ => SmartAppControlState.unknown,
  };
}
