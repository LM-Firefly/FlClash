import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

extension StoredRead on AsyncValue<Object?> {
  /// Not while a failed read is retried, as `isLoading` is.
  bool get isUnread => !hasValue && !hasError;

  NullStatus? failureStatus(BuildContext context) => hasValue || !hasError
      ? null
      : NullStatus(
          label: context.appLocalizations.readFailed,
          description: userFacingErrorMessage(error!, context.appLocalizations),
          illustration: NullStatusIllustration.error,
        );
}
