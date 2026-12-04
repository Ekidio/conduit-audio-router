import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    @MainActor lazy var model = AppModel()
    private var atLogin = false

    override init() {
        Self.migrateSettings()
        super.init()
    }

    /// Az app azonosítója „local.sysau.SysAU” → „hu.ekidio.SysAU” lett: a régi beállítások egyszeri átvétele
    /// (a modell létrehozása előtt, mert az már induláskor olvassa a beállításokat).
    private static func migrateSettings() {
        let old = "local.sysau.SysAU"
        let d = UserDefaults.standard
        guard let me = Bundle.main.bundleIdentifier, me != old, !d.bool(forKey: "migratedFromLocal") else { return }
        if (d.persistentDomain(forName: me) ?? [:]).isEmpty, let prev = d.persistentDomain(forName: old), !prev.isEmpty {
            d.setPersistentDomain(prev, forName: me)
            dlog("Beállítások átvéve: \(old) → \(me) (\(prev.count) kulcs)")
        }
        d.set(true, forKey: "migratedFromLocal")
    }

    func applicationWillFinishLaunching(_ notification: Notification) {
        atLogin = LoginItem.launchedAtLogin
    }

    private var debugMenuWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // fejlesztéshez: a menüsoros panel külön ablakban (képernyőképhez, teszthez)
        if ProcessInfo.processInfo.environment["SYSAU_SHOW_MENU"] != nil {
            MainActor.assumeIsolated {
                let w = NSWindow(contentViewController: NSHostingController(rootView: Themed { MenuPanel(model: self.model) }))
                w.title = "Conduit Menu Preview"
                w.makeKeyAndOrderFront(nil)
                debugMenuWindow = w
            }
        }
        guard atLogin else { return }
        // bejelentkezéskor: csak a menüsorban fut, a fő ablak nem nyílik meg
        dlog("Indítás bejelentkezéskor: ablak nélkül")
        DispatchQueue.main.async {
            for w in NSApp.windows where w.identifier?.rawValue.hasPrefix("main") == true { w.close() }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated { model.shutdown() }
    }
}

@main
struct SysAUApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Window("Conduit", id: "main") {
            Themed { MainWindow(model: delegate.model) }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1180, height: 600)
        .defaultLaunchBehavior(.presented)
        .restorationBehavior(.disabled)
        .commands { AboutCommand(model: delegate.model) }

        Window("About Conduit", id: "about") {
            Themed { AboutView() }
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .restorationBehavior(.disabled)

        MenuBarExtra {
            Themed { MenuPanel(model: delegate.model) }
        } label: {
            MenuBarIcon(model: delegate.model)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView()
        }
    }
}

private struct MenuBarIcon: View {
    @ObservedObject var model: AppModel
    var body: some View {
        Image(systemName: model.isRunning ? "waveform.circle.fill" : "waveform.circle")
    }
}
