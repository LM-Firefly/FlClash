import 'generated/links.g.dart';

/// The links the system opens the app with; those nobody listens for are held.
Stream<Uri> openedLinks() => Stream.multi((controller) async {
  void add(String link) {
    if (Uri.tryParse(link) case final uri?) {
      controller.add(uri);
    }
  }

  LinksListener.setUp(_Listener(add));
  controller.onCancel = () => LinksListener.setUp(null);
  final held = await LinksApi().take();
  held.forEach(add);
});

class _Listener implements LinksListener {
  const _Listener(this._add);

  final void Function(String link) _add;

  @override
  void opened(String link) => _add(link);
}
