import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/error_message.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/form/form.dart';
import 'package:fl_clash/ui/ui.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Stays open on a [save] that throws, so another User-Agent can be tried. An
/// empty `userAgent` leaves it to the link.
Future<void> showMitmModuleUrlForm(
  BuildContext context, {
  required String title,
  required bool Function(String url) accepts,
  required Future<void> Function(String url, String userAgent) save,
  String url = '',
  String? userAgent,
}) => showFormSheet<void>(
  context: context,
  builder: (_) => _MitmModuleUrlForm(
    title: title,
    accepts: accepts,
    save: save,
    url: url,
    userAgent: userAgent ?? '',
  ),
);

class _MitmModuleUrlForm extends StatefulWidget {
  const _MitmModuleUrlForm({
    required this.title,
    required this.accepts,
    required this.save,
    required this.url,
    required this.userAgent,
  });

  final String title;
  final bool Function(String url) accepts;
  final Future<void> Function(String url, String userAgent) save;
  final String url;
  final String userAgent;

  @override
  State<_MitmModuleUrlForm> createState() => _MitmModuleUrlFormState();
}

class _MitmModuleUrlFormState extends State<_MitmModuleUrlForm> {
  late final _urlController = TextEditingController(text: widget.url);
  late final _isOwn =
      widget.userAgent.isNotEmpty &&
      !mitmModuleUserAgents.containsKey(widget.userAgent);
  late final _ownController = TextEditingController(
    text: _isOwn ? widget.userAgent : '',
  );

  /// The default is empty, and a User-Agent of the user's own null.
  late String? _app = _isOwn ? null : widget.userAgent;
  bool _attempted = false;
  bool _saving = false;
  String? _failure;

  @override
  void dispose() {
    _urlController.dispose();
    _ownController.dispose();
    super.dispose();
  }

  String? get _urlIssue {
    final appLocalizations = context.appLocalizations;
    final url = _urlController.text.trim();
    if (url.isEmpty) {
      return appLocalizations.emptyTip(appLocalizations.url);
    }
    return widget.accepts(url)
        ? null
        : appLocalizations.urlTip(appLocalizations.url);
  }

  String? get _ownIssue {
    final appLocalizations = context.appLocalizations;
    return _app == null && _ownController.text.trim().isEmpty
        ? appLocalizations.emptyTip(appLocalizations.userAgent)
        : null;
  }

  void _handleChanged([String? _]) {
    setState(() {
      _failure = null;
    });
  }

  Future<void> _submit() async {
    if (_saving) {
      return;
    }
    if (_urlIssue != null || _ownIssue != null) {
      setState(() {
        _attempted = true;
      });
      return;
    }
    setState(() {
      _saving = true;
      _failure = null;
    });
    try {
      await widget.save(
        _urlController.text.trim(),
        _app ?? _ownController.text.trim(),
      );
    } catch (error, stack) {
      commonPrint.log(
        '${widget.title} ===> ${compactError(error)}, $stack',
        logLevel: LogLevel.warning,
      );
      if (mounted) {
        setState(() {
          _saving = false;
          _failure = userFacingErrorMessage(error, context.appLocalizations);
        });
      }
      return;
    }
    if (!mounted) {
      return;
    }
    final navigator = Navigator.of(context);
    final route = ModalRoute.of(context)!;
    route.isCurrent ? navigator.pop() : navigator.removeRoute(route);
  }

  String _labelOf(String? app) {
    final appLocalizations = context.appLocalizations;
    return switch (app) {
      null => appLocalizations.custom,
      '' => appLocalizations.defaultText,
      _ => mitmModuleUserAgents[app]!,
    };
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final urlIssue = _attempted ? _urlIssue : null;
    final ownIssue = _attempted ? _ownIssue : null;
    return PopScope(
      canPop: !_saving,
      child: FormPage(
        title: widget.title,
        saveLabel: appLocalizations.submit,
        saving: _saving,
        onSave: _submit,
        error: _failure ?? urlIssue ?? ownIssue,
        children: [
          generateSection(
            items: [
              FormRow(
                title: appLocalizations.url,
                invalid: urlIssue != null,
                trailing: FormRowTextField(
                  controller: _urlController,
                  autofocus: true,
                  hintText: appLocalizations.required,
                  keyboardType: TextInputType.url,
                  textInputAction: TextInputAction.done,
                  autocorrect: false,
                  enableIMEPersonalizedLearning: false,
                  inputFormatters: TextInputLimits.limit(TextInputLimits.url),
                  onChanged: _handleChanged,
                  onFieldSubmitted: (_) => _submit(),
                ),
              ),
              ListItem<String?>.options(
                title: Text(appLocalizations.userAgent),
                options: ['', ...mitmModuleUserAgents.keys, null],
                value: _app,
                textBuilder: _labelOf,
                enabled: !_saving,
                onChanged: (app) {
                  _app = app;
                  _handleChanged();
                },
              ),
              if (_app == null)
                FormRow(
                  title: appLocalizations.custom,
                  invalid: ownIssue != null,
                  trailing: FormRowTextField(
                    controller: _ownController,
                    hintText: appLocalizations.required,
                    textInputAction: TextInputAction.done,
                    autocorrect: false,
                    enableIMEPersonalizedLearning: false,
                    inputFormatters: [
                      FilteringTextInputFormatter.deny(
                        RegExp(r'[\x00-\x1f\x7f-\x9f]'),
                      ),
                      ...TextInputLimits.limit(TextInputLimits.userAgent),
                    ],
                    onChanged: _handleChanged,
                    onFieldSubmitted: (_) => _submit(),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
