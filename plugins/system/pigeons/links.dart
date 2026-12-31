import 'package:pigeon/pigeon.dart';

@HostApi()
abstract class LinksApi {
  /// The links held so far. From here on each one is offered to [LinksListener].
  List<String> take();
}

@FlutterApi()
abstract class LinksListener {
  void opened(String link);
}
