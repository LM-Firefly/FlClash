import Flutter

/// Never written `system.SystemPlugin`: that `system` is libc's function.
@MainActor
public final class SystemPlugin: NSObject, @preconcurrency FlutterPlugin {
  public static func register(with registrar: FlutterPluginRegistrar) {
    let messenger = registrar.messenger()
    let links = OpenedLinks(listener: LinksListener(binaryMessenger: messenger))
    LinksApiSetup.setUp(binaryMessenger: messenger, api: links)
    IosCertificatesApiSetup.setUp(
      binaryMessenger: messenger, api: Certificates(registrar: registrar))
    IosDeviceApiSetup.setUp(binaryMessenger: messenger, api: DeviceNames())
    IosProcessApiSetup.setUp(binaryMessenger: messenger, api: ProcessMemory())
    registrar.addSceneDelegate(links)
  }
}
