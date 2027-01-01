import 'package:fl_clash/host/service.dart';

import 'api/core_api.dart';
import 'tunnel/host.dart';

/// Where the Core runs, which also decides who owns its run and its usage
/// records.
sealed class CoreHosting {
  const CoreHosting();

  bool get separateProcess;
}

final class ChildProcessHosting extends CoreHosting {
  const ChildProcessHosting();

  @override
  bool get separateProcess => true;
}

final class AndroidServiceHosting extends CoreHosting {
  final Service service;

  const AndroidServiceHosting(this.service);

  @override
  bool get separateProcess => false;
}

/// The system can run the extension without the app.
final class TunnelHosting extends CoreHosting {
  final TunnelHost host;

  const TunnelHosting(this.host);

  @override
  bool get separateProcess => true;
}

abstract interface class CoreBackend {
  CoreApi get api;

  CoreHosting get hosting;

  Future<void> close();
}
