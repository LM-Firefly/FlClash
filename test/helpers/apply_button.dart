import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// The bar button of an `ApplyScope`.
Finder applyButton() => find.byWidgetPredicate(
  (widget) =>
      widget is IconButton &&
      widget.tooltip == currentAppLocalizations.applyNow,
  description: 'apply button',
);

bool canApply(WidgetTester tester) =>
    tester.widget<IconButton>(applyButton()).onPressed != null;
