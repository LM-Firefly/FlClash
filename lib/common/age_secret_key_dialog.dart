import 'package:fl_clash/ui/ui.dart';
import 'package:flutter/widgets.dart';

import 'context.dart';

class AgeSecretKeyDialog extends StatefulWidget {
  const AgeSecretKeyDialog({
    super.key,
    required this.value,
    required this.refusal,
    required this.save,
    required this.refusalOf,
  });

  final String value;
  final String? refusal;
  final Future<void> Function(String key) save;
  final String? Function(Object error) refusalOf;

  @override
  State<AgeSecretKeyDialog> createState() => _AgeSecretKeyDialogState();
}

class _AgeSecretKeyDialogState extends State<AgeSecretKeyDialog> {
  late final _controller = TextEditingController(text: widget.value);
  late String? _issue = widget.refusal;
  bool _saving = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving) return;
    final key = _controller.text.trim();
    if (key.isEmpty) {
      final l = context.appLocalizations;
      setState(() => _issue = l.emptyTip(l.ageSecretKey));
      return;
    }
    setState(() {
      _saving = true;
      _issue = null;
    });
    final saved = widget.save(key);
    String? refusal;
    try {
      await saved;
    } catch (error) {
      refusal = widget.refusalOf(error);
    }
    if (!mounted) return;
    if (refusal == null) {
      final navigator = Navigator.of(context);
      final route = ModalRoute.of(context)!;
      route.isCurrent
          ? navigator.pop(() => saved)
          : navigator.removeRoute(route, () => saved);
      return;
    }
    setState(() {
      _saving = false;
      _issue = refusal;
    });
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    return PopScope(
      canPop: !_saving,
      child: AlertDialog(
        title: appLocalizations.ageEncryptedProfile,
        hasFields: true,
        actions: [
          TextButton(
            onPressed: _saving ? null : () => Navigator.of(context).pop(),
            child: Text(appLocalizations.cancel),
          ),
          TextButton(
            onPressed: _saving ? null : _submit,
            child: Text(appLocalizations.submit),
          ),
        ],
        child: SecretTextFormField(
          controller: _controller,
          autofocus: true,
          maxLines: null,
          onFieldSubmitted: (_) => _submit(),
          decoration: InputDecoration(
            hintText: appLocalizations.ageSecretKey,
            errorText: _issue,
            errorMaxLines: 3,
          ),
        ),
      ),
    );
  }
}
