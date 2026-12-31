import 'package:flutter/widgets.dart';

final _asked = <bool Function()>{};
int _running = 0;

/// Whether something would be lost if the app ended with its window hidden.
bool get isKeptOpen => _running > 0 || _asked.any((keeps) => keeps());

Future<T> keepOpenDuring<T>(Future<T> Function() act) async {
  _running++;
  try {
    return await act();
  } finally {
    _running--;
  }
}

/// Asked for as long as this is there, each time the app is about to end.
mixin KeepsOpen<T extends StatefulWidget> on State<T> {
  bool get keepsOpen;

  bool _keeps() => keepsOpen;

  @override
  void initState() {
    super.initState();
    _asked.add(_keeps);
  }

  @override
  void dispose() {
    _asked.remove(_keeps);
    super.dispose();
  }
}

class KeptOpen extends StatefulWidget {
  final Widget child;

  const KeptOpen({super.key, required this.child});

  @override
  State<KeptOpen> createState() => _KeptOpenState();
}

class _KeptOpenState extends State<KeptOpen> with KeepsOpen<KeptOpen> {
  @override
  bool get keepsOpen => true;

  @override
  Widget build(BuildContext context) => widget.child;
}
