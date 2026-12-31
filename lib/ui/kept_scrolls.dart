import 'package:flutter/widgets.dart';

const _most = 200;

/// Where the pages with a [PageStorageKey] are scrolled to, in a form the next
/// app can be given.
class KeptScrolls extends PageStorageBucket {
  final offsets = <String, double>{};

  static String? _nameOf(BuildContext context) {
    final names = <Object?>[];
    void add(Widget widget) {
      if (widget.key case final PageStorageKey<Object?> key) {
        names.add(key.value);
      }
    }

    add(context.widget);
    context.visitAncestorElements((element) {
      add(element.widget);
      return element.widget is! PageStorage;
    });
    return names.isEmpty ? null : names.join('/');
  }

  @override
  void writeState(BuildContext context, dynamic data, {Object? identifier}) {
    super.writeState(context, data, identifier: identifier);
    if (data is double && identifier == null) {
      if (_nameOf(context) case final name?) {
        offsets
          ..remove(name)
          ..[name] = data;
        if (offsets.length > _most) {
          offsets.remove(offsets.keys.first);
        }
      }
    }
  }

  @override
  dynamic readState(BuildContext context, {Object? identifier}) =>
      super.readState(context, identifier: identifier) ??
      (identifier == null ? offsets[_nameOf(context)] : null);
}
