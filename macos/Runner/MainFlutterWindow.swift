import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
    private var isOpened = false

    func open(atLogin: Bool) {
        isOpened = true
        if !atLogin {
            Bridge.function("flclash_make_way", as: (@convention(c) () -> Void).self)?()
            Bridge.function("flclash_blank_open", as: (@convention(c) (NSWindow) -> Void).self)?(self)
        }
        let hasBlank = isVisible
        let controller = FlutterViewController()
        if hasBlank {
            controller.backgroundColor = backgroundColor
        }
        let frame = self.frame
        contentViewController = controller
        setFrame(frame, display: true)
        RegisterGeneratedPlugins(registry: controller)
        if !hasBlank {
            orderFront(nil)
            setIsVisible(false)
        }
    }

    // AppKit shows it with the nib, before the app knows if it started at login.
    override public func order(_ place: NSWindow.OrderingMode, relativeTo otherWin: Int) {
        if isOpened {
            super.order(place, relativeTo: otherWin)
        }
    }
}

private enum Bridge {
    static let library = dlopen("@rpath/bridge.framework/bridge", RTLD_LAZY)

    static func function<Function>(_ name: String, as type: Function.Type) -> Function? {
        library.flatMap { dlsym($0, name) }.map { unsafeBitCast($0, to: type) }
    }
}
