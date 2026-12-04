import SwiftUI

// MARK: - Fő ablak: stúdiós monitor-kontroller – master · appok · kimenetek

struct MainWindow: View {
    @ObservedObject var model: AppModel
    @State private var picker: PickTarget?
    @State private var renameText = ""

    var body: some View {
        VStack(spacing: 0) {
            StudioHeader(model: model)
            HStack(alignment: .top, spacing: 10) {
                MasterPanel(model: model, picker: $picker)
                CenterPanel(model: model, picker: $picker)
                OutputsPanel(model: model, picker: $picker)
            }
            .padding(10)
        }
        .background(ThemeBackdrop())
        .ignoresSafeArea()
        .font(DS.font(12))
        .environment(\.colorScheme, Studio.p.isLight ? .light : .dark)
        .sheet(item: $picker) { t in
            EffectPickerSheet(components: model.components) { c in
                picker = nil
                model.load(AppModel.item(for: c), into: t.strip, replacing: t.replacing)
            }
        }
        .alert("Error", isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.errorMessage ?? "")
        }
        .alert("Rename Device", isPresented: Binding(get: { model.renamingUID != nil },
                                                     set: { if !$0 { model.renamingUID = nil } })) {
            TextField("Name", text: $renameText)
            Button("Save") { if let uid = model.renamingUID { model.renameDevice(uid, to: renameText) } }
            Button("Use Original Name") { if let uid = model.renamingUID { model.renameDevice(uid, to: "") } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(model.renamingUID.map { "System name: \(model.originalName($0))" } ?? "")
        }
        .onChange(of: model.renamingUID) { _, uid in renameText = uid.map { model.displayName($0) } ?? "" }
        .frame(minWidth: 1120, minHeight: 540)
        .background(WindowVisibilityReader(visible: Binding(get: { model.mainWindowVisible },
                                                            set: { model.mainWindowVisible = $0 })))
    }
}

// MARK: - Fejléc: név, presetek, állapot

/// Figyelmeztetés a fejlécben, ha nem megy át hang; kattintásra részletek és teendő
struct AudioProblemBadge: View {
    @ObservedObject var model: AppModel
    let problem: AppModel.AudioProblem
    @State private var open = false

    var body: some View {
        Button { open = true } label: {
            HStack(spacing: 5) {
                Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 10, weight: .bold))
                Text(problem.title.uppercased()).font(DS.font(9, .bold)).tracking(0.6).lineLimit(1)
            }
            .foregroundStyle(Color(hex: 0xFFB648))
            .padding(.horizontal, 9).padding(.vertical, 5)
            .background(Capsule().fill(Color(hex: 0xFFB648).opacity(0.12)))
            .overlay(Capsule().strokeBorder(Color(hex: 0xFFB648).opacity(0.55), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .help(problem.detail)
        .popover(isPresented: $open, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 10) {
                Text(problem.title).font(DS.font(12, .bold))
                Text(problem.detail).font(DS.font(11)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Spacer()
                    if problem == .noPermission {
                        Button("Open System Settings") { model.openPrivacySettings(); open = false }
                    }
                    Button("Restart Audio") { model.restartAudio(); open = false }
                        .keyboardShortcut(.defaultAction)
                }
            }
            .padding(14)
            .frame(width: 300)
        }
    }
}

struct StudioHeader: View {
    @ObservedObject var model: AppModel
    @Environment(\.openWindow) private var openWindow
    @State private var saving = false
    @State private var name = ""

    var body: some View {
        HStack(spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                GlowTitle(text: "Conduit", size: 19)
                Text("AUDIO ROUTER").font(DS.font(8.5, .semibold)).tracking(2.2).foregroundStyle(Studio.textSoft)
            }
            .fixedSize()
            Spacer(minLength: 16)
            Button { step(-1) } label: { Image(systemName: "chevron.left").font(.system(size: 11, weight: .bold)) }
                .buttonStyle(StudioButtonStyle(compact: true)).disabled(model.presets.isEmpty).help("Previous preset")
            presetMenu.frame(width: 240)
            Button { step(1) } label: { Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold)) }
                .buttonStyle(StudioButtonStyle(compact: true)).disabled(model.presets.isEmpty).help("Next preset")
            Button("SAVE") { name = model.activePresetName ?? ""; saving = true }
                .buttonStyle(StudioButtonStyle(compact: true))
                .help("Save the whole setup as a preset (apps, outputs, effects)")
                .popover(isPresented: $saving, arrowEdge: .bottom) { savePopover }
            Spacer(minLength: 16)
            if let problem = model.audioProblem {
                AudioProblemBadge(model: model, problem: problem)
            } else {
                Text(status).font(DS.mono(9.5)).foregroundStyle(Studio.textSoft).lineLimit(1)
            }
            Button { openWindow(id: "about") } label: {
                Image(systemName: "info").font(.system(size: 11, weight: .bold))
            }
            .buttonStyle(StudioButtonStyle(compact: true))
            .help("About Conduit")
            SettingsLink {
                Image(systemName: "gearshape").font(.system(size: 11, weight: .bold))
            }
            .buttonStyle(StudioButtonStyle(compact: true))
            .help("Settings – themes (⌘,)")
            StudioPowerButton(on: model.isOn, size: 28) { model.isOn.toggle() }
                .help(model.isOn ? "Turn Conduit off" : "Turn Conduit on")
        }
        .padding(.leading, 86).padding(.trailing, 12)
        .frame(height: 44)
        .background(LinearGradient(colors: [Studio.p.headerTop.opacity(Studio.p.panelOpacity < 1 ? 0.7 : 1),
                                            Studio.p.headerBottom.opacity(Studio.p.panelOpacity < 1 ? 0.7 : 1)], startPoint: .top, endPoint: .bottom))
        .overlay(alignment: .bottom) { Rectangle().fill(Studio.edge).frame(height: 1) }
    }

    private var status: String {
        guard model.isRunning else { return model.isOn ? "STARTING…" : "OFF" }
        return "\(Int(model.sampleRate / 1000)) kHz · \(model.runningOutputs.count) \(model.runningOutputs.count == 1 ? "output" : "outputs")"
    }

    private var presetMenu: some View {
        Menu {
            if model.presets.isEmpty { Text("No saved presets yet") }
            ForEach(model.presets) { p in
                Button { model.loadPreset(p) } label: {
                    if model.activePresetName == p.name { Label(p.name, systemImage: "checkmark") } else { Text(p.name) }
                }
            }
            if !model.presets.isEmpty {
                Divider()
                Menu("Delete") {
                    ForEach(model.presets) { p in Button(p.name, role: .destructive) { model.deletePreset(p) } }
                }
            }
        } label: {
            StudioPill(text: model.activePresetName ?? "Presets", led: model.activePresetName != nil, maxWidth: .infinity)
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
    }

    private var savePopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Save Preset").font(DS.font(13, .bold))
            TextField("Preset name", text: $name).textFieldStyle(.roundedBorder).frame(width: 220).onSubmit(save)
            HStack {
                Spacer()
                Button("Cancel") { saving = false }
                Button("Save", action: save).keyboardShortcut(.defaultAction)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(16)
    }

    private func save() {
        let n = name.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty else { return }
        model.savePreset(named: n)
        saving = false
    }

    private func step(_ d: Int) {
        guard !model.presets.isEmpty else { return }
        let i = model.presets.firstIndex { $0.name == model.activePresetName } ?? (d > 0 ? -1 : 0)
        let j = (i + d + model.presets.count) % model.presets.count
        model.loadPreset(model.presets[j])
    }
}

// MARK: - Master: nagy hangerőgomb, balansz, BOOST, MUTE, kijelző, L/R szintmérő, master FX, kimenet, be/ki

struct MasterPanel: View {
    @ObservedObject var model: AppModel
    @Binding var picker: PickTarget?
    @State private var showFX = false
    @State private var lastVolume = 0.5

    var body: some View {
        StudioPanel {
            VStack(spacing: 12) {
                HStack(spacing: 6) {
                    fxPill
                    ChainPowerButton(strip: model.master, what: "Master")
                    Spacer()
                    outPill
                }
                Spacer(minLength: 0)
                if Studio.p.spectrum {
                    SpectrumBars(live: model.live).frame(height: 38).padding(.horizontal, 14)
                }
                VStack(spacing: 3) {
                    StudioSmallKnob(value: $model.balance, size: 30)
                    StudioLabel(text: "BAL", size: 7.5)
                }
                .help(model.balance.magnitude < 0.01 ? "Balance: center" :
                      String(format: "Balance: %@ %d", model.balance < 0 ? "left" : "right", Int(abs(model.balance) * 100)))
                StudioBigKnob(value: Binding(get: { model.mainVolume }, set: { model.setMainVolume($0) }),
                              live: model.live, size: 184, defaultValue: 0.5, boot: model.bootDate)
                    .help("Main volume – for all outputs (F11/F12 too) · drag or scroll · double-click: 50%")
                HStack(spacing: 8) {
                    Button("BOOST") { model.boost.toggle() }
                        .buttonStyle(StudioButtonStyle(active: model.boost, tint: Studio.amber))
                        .help("Boost up to 200%")
                    Button("MUTE") { toggleMute() }
                        .buttonStyle(StudioButtonStyle(active: muted, tint: Studio.red, large: true))
                    Text(model.mainVolumeText)
                        .font(DS.font(13.5, .medium)).monospacedDigit().foregroundStyle(Studio.text)
                        .frame(width: 52, height: 30)
                        .studioRecess(6)
                }
                StudioLRMeter(live: model.live)
                Spacer(minLength: 0)
            }
        }
        .frame(width: 286)
    }

    private var muted: Bool { model.mainVolume == 0 }

    private func toggleMute() {
        if muted { model.setMainVolume(lastVolume > 0 ? lastVolume : 0.5) } else { lastVolume = model.mainVolume; model.setMainVolume(0) }
    }

    private var fxPill: some View {
        Button { showFX.toggle() } label: {
            StudioPill(text: model.master.inserts.isEmpty ? "FX" : "FX · \(model.master.inserts.count)",
                       led: model.master.inserts.contains { !$0.bypassed })
        }
        .buttonStyle(.plain)
        .help("Master Audio Unit effects (applied to all sound)")
        .popover(isPresented: $showFX, arrowEdge: .bottom) {
            FXChainPanel(strip: model.master, model: model, picker: $picker, title: "Master FX")
                .padding(14).frame(width: 260)
        }
    }

    private var outPill: some View {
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
            StudioPill(text: "OUT", led: model.isRunning, ledColor: Studio.blue)
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        .help(model.activeOutputs.map(\.name).joined(separator: " + "))
    }
}

struct EffectPickerSheet: View {
    let components: [EffectComponent]
    let onPick: (EffectComponent) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var selection: EffectComponent.ID?

    private var filtered: [EffectComponent] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return components }
        return components.filter { $0.name.lowercased().contains(q) || $0.manufacturer.lowercased().contains(q) }
    }

    var body: some View {
        let groups = Dictionary(grouping: filtered, by: \.manufacturer)
        let makers = groups.keys.sorted { a, b in
            if a == "Apple" { return true }; if b == "Apple" { return false }
            return a.localizedCaseInsensitiveCompare(b) == .orderedAscending
        }
        NavigationStack {
            List(selection: $selection) {
                ForEach(makers, id: \.self) { maker in
                    Section(maker) {
                        ForEach(groups[maker] ?? []) { c in
                            HStack {
                                Text(c.name)
                                Spacer()
                                if c.isV3 { Text("AUv3").font(.caption2).foregroundStyle(.secondary) }
                            }
                            .tag(c.id)
                        }
                    }
                }
            }
            .searchable(text: $query, placement: .toolbar, prompt: "Name or manufacturer")
            .navigationTitle("Add Effect")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") { pick() }
                        .disabled(selection == nil)
                        .keyboardShortcut(.defaultAction)
                }
            }
            .onKeyPress(.return) { pick(); return .handled }
        }
        .frame(width: 440, height: 520)
    }

    private func pick() {
        guard let id = selection, let c = components.first(where: { $0.id == id }) else { return }
        onPick(c)
    }
}

