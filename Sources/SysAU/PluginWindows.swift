import AppKit
import AVFoundation
import CoreAudioKit

/// Az effektek saját (vagy generikus) felületét külön lebegő ablakban jeleníti meg.
/// A plugin nézete a saját natív méretén marad; az ablak ehhez igazodik (képernyőre vágva),
/// és ha nem fér ki, görgethető – így a teljes plugin mindig elérhető.
@MainActor
final class PluginWindows: NSObject, NSWindowDelegate {
    static let shared = PluginWindows()
    private var hosts: [UUID: PluginHost] = [:]

    func show(_ slot: EffectSlot, title: String? = nil) {
        if let h = hosts[slot.id] {
            if let title { h.window.title = title }
            bringForward(h.window)
            return
        }
        dlog("plugin UI kérés: \(slot.name)")
        slot.unit.auAudioUnit.requestViewController { [weak self] vc in
            DispatchQueue.main.async {
                dlog("plugin UI válasz: \(slot.name) vc=\(vc.map { String(describing: type(of: $0)) } ?? "nil")")
                guard let self else { return }
                let controller = vc ?? Self.genericController(for: slot)
                let host = PluginHost(controller: controller, title: title ?? "\(slot.name) — \(slot.manufacturer)")
                host.window.delegate = self
                self.hosts[slot.id] = host
                self.bringForward(host.window)
            }
        }
    }

    /// Végleges bezárás (az effekt eltávolításakor).
    func close(_ slot: EffectSlot) {
        guard let h = hosts.removeValue(forKey: slot.id) else { return }
        h.window.delegate = nil
        h.window.close()
    }

    private func bringForward(_ w: NSWindow) {
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
    }

    /// A bezárás gomb csak elrejti az ablakot: a plugin nézete (és vele az állapota) megmarad.
    /// Az AU-k egy része (pl. a DAWEKI FX Bundle) a saját nézetét csak egyszer adja ki; újrakérve
    /// a generikus, alapértékeket mutató nézet jönne.
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        sender.orderOut(nil)
        return false
    }

    private static func genericController(for slot: EffectSlot) -> NSViewController {
        let vc = NSViewController()
        let generic = AUGenericView(audioUnit: slot.unit.audioUnit)
        generic.showsExpertParameters = true
        vc.view = generic
        vc.preferredContentSize = generic.frame.size
        return vc
    }
}

/// Egy plugin ablaka: görgethető tároló, amely a plugin nézetét natív méretben tartja.
@MainActor
private final class PluginHost: NSObject {
    let window: NSPanel
    private let controller: NSViewController
    var pluginView: NSView { controller.view }
    private let container = FlippedView()
    private let scroll = NSScrollView()
    private var sizeObservation: NSKeyValueObservation?
    private var frameObserver: NSObjectProtocol?

    init(controller: NSViewController, title: String) {
        self.controller = controller
        window = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 480, height: 320),
                         styleMask: [.titled, .closable, .resizable, .miniaturizable],
                         backing: .buffered, defer: false)
        super.init()

        let size = Self.nativeSize(of: controller)
        let pluginView = controller.view
        pluginView.translatesAutoresizingMaskIntoConstraints = true
        pluginView.autoresizingMask = []
        pluginView.frame = NSRect(origin: .zero, size: size)
        container.frame = pluginView.frame
        container.addSubview(pluginView)

        scroll.documentView = container
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false

        let host = NSViewController()
        host.view = scroll
        host.addChild(controller)

        window.title = title
        window.contentViewController = host
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.isFloatingPanel = true
        window.contentMaxSize = size
        fit(to: size)
        window.center()
        dlog("plugin ablak: natív méret \(size)")

        // a plugin később is átméretezheti magát (AUv3: preferredContentSize, AUv2: frame)
        sizeObservation = controller.observe(\.preferredContentSize, options: [.new]) { [weak self] c, _ in
            DispatchQueue.main.async { self?.pluginResized(Self.nativeSize(of: c)) }
        }
        pluginView.postsFrameChangedNotifications = true
        frameObserver = NotificationCenter.default.addObserver(forName: NSView.frameDidChangeNotification,
                                                               object: pluginView, queue: .main) { [weak self] n in
            guard let v = n.object as? NSView else { return }
            let s = v.frame.size
            MainActor.assumeIsolated { self?.pluginResized(s) }
        }
    }

    deinit {
        if let frameObserver { NotificationCenter.default.removeObserver(frameObserver) }
    }

    private func pluginResized(_ size: NSSize) {
        guard size.width >= 50, size.height >= 50, size != container.frame.size else { return }
        if controller.view.frame.size != size { controller.view.setFrameSize(size) }
        container.setFrameSize(size)
        window.contentMaxSize = size
        fit(to: size)
        dlog("plugin ablak átméretezve: \(size)")
    }

    /// Az ablak tartalma a plugin méretére áll, de legfeljebb a képernyő látható részéig.
    private func fit(to size: NSSize) {
        let screen = (window.screen ?? NSScreen.main)?.visibleFrame.size ?? NSSize(width: 1440, height: 900)
        let titleBar = window.frame.height - window.contentLayoutRect.height
        let content = NSSize(width: min(size.width, screen.width - 40),
                             height: min(size.height, screen.height - titleBar - 40))
        window.setContentSize(content)
    }

    /// A plugin valódi mérete: a bejelentett, a nézet- és az alnézet-keretek közül a legnagyobb.
    static func nativeSize(of c: NSViewController) -> NSSize {
        var w: CGFloat = 0, h: CGFloat = 0
        func take(_ s: NSSize) { if s.width >= 50 && s.height >= 50 { w = max(w, s.width); h = max(h, s.height) } }
        take(c.preferredContentSize)
        take(c.view.frame.size)
        for sub in c.view.subviews { take(NSSize(width: sub.frame.maxX, height: sub.frame.maxY)) }
        if w < 50 || h < 50 { take(c.view.fittingSize) }
        if w < 50 || h < 50 { return NSSize(width: 480, height: 320) }
        return NSSize(width: ceil(w), height: ceil(h))
    }
}

private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}
