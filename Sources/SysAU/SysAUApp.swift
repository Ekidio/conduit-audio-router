import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    @MainActor lazy var model = AppModel()
    private var atLogin = false

    func applicationWillFinishLaunching(_ notification: Notification) {
        atLogin = LoginItem.launchedAtLogin
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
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
        Window("SysAU", id: "main") {
            MainWindow(model: delegate.model)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1180, height: 600)
        .defaultLaunchBehavior(.presented)
        .restorationBehavior(.disabled)
        .commands { AboutCommand(model: delegate.model) }

        Window("About SysAU", id: "about") {
            AboutView()
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .restorationBehavior(.disabled)

        MenuBarExtra {
            MenuPanel(model: delegate.model)
        } label: {
            MenuBarIcon(model: delegate.model)
        }
        .menuBarExtraStyle(.window)
    }
}

private struct MenuBarIcon: View {
    @ObservedObject var model: AppModel
    var body: some View {
        Image(systemName: model.isRunning ? "waveform.circle.fill" : "waveform.circle")
    }
}
