import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/l10n/l10n.dart';

class BatchInput<T> {
  static const maxShownIssues = 3;

  final String label;
  final String formatTip;
  final ParsedInput<T> Function(String text) parse;
  final String Function(InputIssue issue) issueMessage;

  const BatchInput({
    required this.label,
    required this.formatTip,
    required this.parse,
    required this.issueMessage,
  });

  String? issuesOf(AppLocalizations appLocalizations, ParsedInput<T>? parsed) {
    if (parsed == null || parsed.isValid) {
      return null;
    }
    return parsed.issues
        .take(maxShownIssues)
        .map(
          (issue) =>
              appLocalizations.lineIssueTip(issue.line, issueMessage(issue)),
        )
        .join('\n');
  }

  /// [issuesOf], or once a save was [attempted], that nothing was entered.
  String? errorOf(
    AppLocalizations appLocalizations,
    ParsedInput<T>? parsed, {
    required bool attempted,
  }) {
    final issues = issuesOf(appLocalizations, parsed);
    if (issues != null) {
      return issues;
    }
    if (attempted && parsed?.entries.isNotEmpty != true) {
      return appLocalizations.emptyTip(label);
    }
    return null;
  }
}
