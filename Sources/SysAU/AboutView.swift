import SwiftUI

// MARK: - About panel (studio look)

struct AboutView: View {
    private var version: String {
        let info = Bundle.main.infoDictionary
        let v = info?["CFBundleShortVersionString"] as? String ?? "?"
        let b = info?["CFBundleVersion"] as? String ?? "?"
        return "Version \(v) (\(b))"
    }

    var body: some View {
        VStack(spacing: 18) {
            VStack(spacing: 6) {
                Image(systemName: "waveform.circle.fill")
                    .font(.system(size: 54, weight: .regular))
                    .foregroundStyle(Studio.blue)
                    .shadow(color: Studio.blue.opacity(0.7), radius: 10)
                GlowTitle(text: "Conduit", size: 30)
                Text("AUDIO ROUTER").font(DS.font(9.5, .semibold)).tracking(2.6).foregroundStyle(Studio.textSoft)
                Text(version).font(DS.mono(10)).foregroundStyle(Studio.textSoft.opacity(0.8)).padding(.top, 2)
            }

            Text("System audio router for macOS: send every app to the speakers you choose, play on several outputs at once, keep them in sync and shape the sound with your own Audio Unit effects.")
                .font(DS.font(11.5)).foregroundStyle(Studio.text.opacity(0.9))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: 340)

            VStack(alignment: .leading, spacing: 7) {
                feature("arrow.triangle.branch", "Per-app volume, mute and output routing")
                feature("hifispeaker.2", "Multi-output playback: built-in, wired and Bluetooth together")
                feature("timer", "Per-output delay and level, Auto Sync with the microphone")
                feature("slider.horizontal.3", "Audio Unit effects on the master and on every output")
            }
            .padding(14)
            .frame(width: 340, alignment: .leading)
            .studioRecess(10)

            VStack(spacing: 3) {
                Text("Free software · made by EKIDIO SOUND")
                    .font(DS.font(10, .semibold)).foregroundStyle(Studio.textSoft)
                Text("© 2026 EKIDIO SOUND. All rights reserved.")
                    .font(DS.font(9.5)).foregroundStyle(Studio.textSoft.opacity(0.75))
            }
        }
        .padding(.horizontal, 28).padding(.top, 34).padding(.bottom, 24)
        .frame(width: 400)
        .background(LinearGradient(colors: [Color(hex: 0x262A33), Studio.window], startPoint: .top, endPoint: .bottom))
        .ignoresSafeArea()
        .environment(\.colorScheme, .dark)
    }

    private func feature(_ icon: String, _ text: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 11, weight: .semibold)).foregroundStyle(Studio.green)
                .frame(width: 16)
            Text(text).font(DS.font(10.5, .medium)).foregroundStyle(Studio.text.opacity(0.88))
        }
    }
}

/// Opens the About window (from the app menu, the header and the menu bar panel)
struct AboutCommand: Commands {
    @ObservedObject var model: AppModel
    @Environment(\.openWindow) private var openWindow
    var body: some Commands {
        CommandMenu("Presets") {
            if model.presets.isEmpty { Text("No saved presets yet") }
            ForEach(Array(model.presets.enumerated()), id: \.element.id) { i, p in
                let b = Button(p.name) { model.loadPreset(p) }
                if i < 9 { b.keyboardShortcut(KeyEquivalent(Character("\(i + 1)")), modifiers: .command) } else { b }
            }
        }
        CommandGroup(replacing: .undoRedo) {
            Button(model.undoName.map { "Undo \($0)" } ?? "Undo") { EditUndo.perform(redo: false, model) }
                .keyboardShortcut("z", modifiers: .command)
            Button(model.redoName.map { "Redo \($0)" } ?? "Redo") { EditUndo.perform(redo: true, model) }
                .keyboardShortcut("z", modifiers: [.command, .shift])
        }
        CommandGroup(replacing: .appInfo) {
            Button("About Conduit") {
                openWindow(id: "about")
                NSApp.activate(ignoringOtherApps: true)
            }
            Divider()
            LoginItemToggle()
        }
    }
}

/// ⌘Z / ⇧⌘Z: szövegszerkesztés közben (pl. átnevezés) a mező saját visszavonása, különben a keverő-lépések
@MainActor enum EditUndo {
    static func perform(redo: Bool, _ model: AppModel) {
        if let r = NSApp.keyWindow?.firstResponder, r is NSText, let um = r.undoManager {
            redo ? um.redo() : um.undo()
        } else {
            redo ? model.redo() : model.undo()
        }
    }
}

/// „Launch at Login” kapcsoló (az app menüjében és a menüsoros panelen)
struct LoginItemToggle: View {
    @ObservedObject private var item = LoginItem.shared
    var body: some View {
        Toggle("Launch at Login (menu bar only)", isOn: Binding(get: { item.enabled }, set: { item.set($0) }))
            .onAppear { item.refresh() }
    }
}
