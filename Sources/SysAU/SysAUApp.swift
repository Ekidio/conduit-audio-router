import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    @MainActor lazy var model = AppModel()
    private var atLogin = false

    override init() {
        Self.migrateSettings()
        if #unavailable(macOS 15.0) {
            // macOS 14: nincs .restorationBehavior(.disabled) – ablakok visszaállítása kikapcsolva
            UserDefaults.standard.register(defaults: ["NSQuitAlwaysKeepsWindows": false])
        }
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

/// Belépési pont: macOS 15-től a launch/restoration beállítások SwiftUI-ból mennek, 14.5–14.x alatt
/// ezek nélkül (ott a fő ablak alapból megnyílik, a visszaállítást az AppDelegate kapcsolja ki).
/// A SceneBuilder nem enged `if #available`-t, ezért két vékony App, ugyanazokkal a jelenetekkel.
@main
enum ConduitMain {
    static func main() {
        if #available(macOS 15.0, *) {
            SysAUApp.main()
        } else {
            SysAUAppLegacy.main()
        }
    }
}

@available(macOS 15.0, *)
struct SysAUApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        MainScene(delegate: delegate)
            .defaultLaunchBehavior(.presented)
            .restorationBehavior(.disabled)
        AboutScene()
            .restorationBehavior(.disabled)
        SharedScenes(delegate: delegate)
    }
}

/// macOS 14.5–14.x
struct SysAUAppLegacy: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        MainScene(delegate: delegate)
        AboutScene()
        SharedScenes(delegate: delegate)
    }
}

private struct MainScene: Scene {
    let delegate: AppDelegate
    var body: some Scene {
        Window("Conduit", id: "main") {
            Themed { MainWindow(model: delegate.model) }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1180, height: 600)
        .commands { AboutCommand(model: delegate.model) }
    }
}

private struct AboutScene: Scene {
    var body: some Scene {
        Window("About Conduit", id: "about") {
            Themed { AboutView() }
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
    }
}

private struct SharedScenes: Scene {
    let delegate: AppDelegate
    var body: some Scene {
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
