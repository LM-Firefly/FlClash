import Cocoa
import FlutterMacOS
import ServiceManagement

@main
class AppDelegate: FlutterAppDelegate {
    private var pendingLinks: [String] = []
    private var linksTaken = false
    @objc private(set) var startedAtLogin = false

    static func main() {
        let arguments = CommandLine.arguments
        if let asked = arguments.firstIndex(of: "--login-item") {
            exit(answerLoginItem(arguments.dropFirst(asked + 1).first))
        }
        _ = NSApplicationMain(CommandLine.argc, CommandLine.unsafeArgv)
    }

    override func applicationDidFinishLaunching(_ notification: Notification) {
        let event = NSAppleEventManager.shared().currentAppleEvent
        let isLoginItem = event?.eventID == AEEventID(kAEOpenApplication)
            && event?.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue
                == OSType(keyAELaunchedAsLogInItem)
        startedAtLogin = isLoginItem || CommandLine.arguments.contains("--login")
        (mainFlutterWindow as? MainFlutterWindow)?.open(atLogin: startedAtLogin)
        super.applicationDidFinishLaunching(notification)
    }

    override func applicationWillFinishLaunching(_ notification: Notification) {
        NSAppleEventManager.shared().setEventHandler(
            self,
            andSelector: #selector(handleGetURL(_:withReplyEvent:)),
            forEventClass: AEEventClass(kInternetEventClass),
            andEventID: AEEventID(kAEGetURL)
        )
        super.applicationWillFinishLaunching(notification)
    }

    @objc private func handleGetURL(
        _ event: NSAppleEventDescriptor,
        withReplyEvent _: NSAppleEventDescriptor
    ) {
        guard let link = event.paramDescriptor(forKeyword: keyDirectObject)?.stringValue else {
            return
        }
        if linksTaken {
            NotificationCenter.default.post(name: .flClashApplicationOpenLink, object: link)
        } else {
            pendingLinks.append(link)
        }
    }

    @objc func takePendingLinks() -> [String] {
        linksTaken = true
        defer { pendingLinks = [] }
        return pendingLinks
    }

    override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return false
    }

    override func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        NotificationCenter.default.post(name: .flClashApplicationShouldTerminate, object: nil)
        return .terminateCancel
    }

    override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
      return true
    }

    override func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        NotificationCenter.default.post(name: .flClashApplicationReopen, object: nil)
        return false
    }
}

private func answerLoginItem(_ wish: String?) -> Int32 {
    guard #available(macOS 13.0, *) else {
        return 1
    }
    let item = SMAppService.mainApp
    if wish == "on", item.status != .enabled {
        try? item.register()
    } else if wish == "off", item.status != .notRegistered {
        try? item.unregister()
    }
    switch item.status {
    case .enabled: print("enabled")
    case .requiresApproval: print("requiresApproval")
    case .notFound: print("notFound")
    default: print("notRegistered")
    }
    return 0
}

// `bridge`'s window module observes these; the names are fixed there.
extension Notification.Name {
    static let flClashApplicationShouldTerminate = Notification.Name("FlClashApplicationShouldTerminate")
    static let flClashApplicationReopen = Notification.Name("FlClashApplicationReopen")
    static let flClashApplicationOpenLink = Notification.Name("FlClashApplicationOpenLink")
}
