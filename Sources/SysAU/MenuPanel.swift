import SwiftUI

/// A menüsorból lenyíló gyorspanel.
struct MenuPanel: View {
    @ObservedObject var model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    TileLabel(text: "Conduit", dark: true)
                    Text(model.isRunning ? (model.currentOutput?.name ?? "") : "Off")
                        .font(DS.font(17, .light)).foregroundStyle(DS.onDark).lineLimit(1)
                }
                Spacer()
                PillToggle(isOn: $model.isOn, dark: true)
            }
            Tile(style: .dark, padding: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(model.mainVolumeText).font(DS.font(34, .thin)).monospacedDigit()
                    LevelMeter(live: model.live, dark: true)
                    PillSlider(value: Binding(get: { model.mainVolume }, set: { model.setMainVolume($0) }), label: "Volume", height: 38, knobIcon: "speaker.wave.2.fill", tint: DS.accent)
                }
            }
            Menu {
                Picker("Main output", selection: Binding(get: { model.outputUID }, set: { model.selectOutput(uid: $0) })) {
                    Text("System default").tag(String?.none)
                    Divider()
                    ForEach(model.devices) { d in Label(d.name, systemImage: d.symbol).tag(Optional(d.uid)) }
                }
                .pickerStyle(.inline)
                Divider()
                Section("Also play on") {
                    ForEach(model.devices.filter { !model.isMain($0) }) { d in
                        Toggle(d.name, isOn: Binding(get: { model.isActive(d) }, set: { _ in model.toggleOutput(d) }))
                    }
                }
            } label: {
                PillLabel(text: outputsText, icon: model.currentOutput?.symbol ?? "hifispeaker", height: 36)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
            if !model.presets.isEmpty {
                // gyors presetváltás: egy kattintás (⌘1…⌘9 a fő ablakban is)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                    ForEach(Array(model.presets.prefix(10).enumerated()), id: \.element.id) { i, p in
                        Button { model.loadPreset(p) } label: {
                            PillLabel(text: p.name, icon: i < 9 ? "\(i + 1).circle" : nil,
                                      selected: model.activePresetName == p.name, height: 32)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                        .help("Load preset “\(p.name)”")
                    }
                }
            }
            LoginItemToggle()
                .toggleStyle(.checkbox)
                .font(DS.font(11.5, .medium))
            HStack {
                Button {
                    openWindow(id: "main")
                    NSApp.activate(ignoringOtherApps: true)
                } label: { PillLabel(text: "Open", icon: "macwindow", selected: true, height: 34) }
                .buttonStyle(.plain)
                Spacer()
                Button {
                    openWindow(id: "about")
                    NSApp.activate(ignoringOtherApps: true)
                } label: { PillLabel(text: "About", height: 34) }
                .buttonStyle(.plain)
                Button { NSApp.terminate(nil) } label: { PillLabel(text: "Quit", height: 34) }
                    .buttonStyle(.plain)
                    .keyboardShortcut("q")
            }
        }
        .padding(16)
        .frame(width: 300)
        .background(StripedBackground())
        .environment(\.colorScheme, .light)
        .onAppear { model.refreshDevices() }
    }

    private var outputsText: String {
        let outs = model.activeOutputs
        guard let first = outs.first else { return "Output" }
        return outs.count == 1 ? first.name : "\(first.name) + \(outs.count - 1)"
    }
}
