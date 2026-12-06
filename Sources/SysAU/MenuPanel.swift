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
            Tile(style: .dark, padding: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(model.mainVolumeText).font(DS.font(26, .thin)).monospacedDigit()
                        Spacer()
                        LevelMeter(live: model.live, dark: true).frame(width: 150)
                    }
                    PillSlider(value: Binding(get: { model.mainVolume }, set: { model.setMainVolume($0) }), label: "Volume", height: 34, knobIcon: "speaker.wave.2.fill", tint: DS.accent)
                }
            }
            MiniRouter(model: model)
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
        .frame(width: 360)
        .background(StripedBackground())
        .environment(\.colorScheme, AppTheme.current.palette.menuDark ? .dark : .light)
        .onAppear { model.refreshDevices(); model.menuPanelVisible = true }
        .onDisappear { model.menuPanelVisible = false }
    }

    private var outputsText: String {
        let outs = model.activeOutputs
        guard let first = outs.first else { return "Output" }
        return outs.count == 1 ? first.name : "\(first.name) + \(outs.count - 1)"
    }
}

// MARK: - Mini kezelő: appok és kimenetek gombokkal (a térkép kicsiben)

/// Appok soronként: szín, ikon, élő szint, kimenet-gombok (kattintás: be/ki erre az eszközre, ALL: mindenhol), némítás.
/// Alul a kimenetek: kattintás = be/ki. Ugyanaz a logika, mint a térképen – semmi nem kötődik át magától.
struct MiniRouter: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let colors = FlowColors.assign(model.strips.map(\.key))
        Tile(style: .light, padding: 10) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    TileLabel(text: "Apps")
                    Spacer()
                    Text("click: on/off · ALL: everywhere").font(DS.font(9.5)).foregroundStyle(DS.inkFaint)
                }
                ScrollView(.vertical) {
                    VStack(spacing: 5) {
                        ForEach(model.strips) { s in
                            MiniAppRow(strip: s, model: model, color: colors[s.key] ?? DS.blue)
                        }
                    }
                }
                .frame(maxHeight: 300)
                .fixedSize(horizontal: false, vertical: model.strips.count <= 4)
                Divider().overlay(DS.inkFaint.opacity(0.4))
                TileLabel(text: "Outputs")
                FlowChips(spacing: 5) {
                    ForEach(model.devices) { d in MiniDeviceChip(device: d, model: model) }
                }
            }
        }
    }
}

private struct MiniAppRow: View {
    @ObservedObject var strip: MixerStrip
    @ObservedObject var model: AppModel
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 7) {
                Circle().fill(color).frame(width: 7, height: 7).shadow(color: color, radius: 2)
                icon.frame(width: 16, height: 16)
                Text(strip.name).font(DS.font(11.5, .semibold)).foregroundStyle(strip.muted ? DS.inkFaint : DS.ink)
                    .lineLimit(1).truncationMode(.tail)
                MiniLevel(live: model.live, key: strip.key, color: color)
                    .frame(minWidth: 30, maxWidth: .infinity)
                Text(Fmt.pct(Double(MixerStrip.gain(strip.fader))))
                    .font(DS.mono(9, bold: true)).monospacedDigit().foregroundStyle(DS.inkSoft)
                Button { model.toggleMute(strip) } label: {
                    Text("M").font(DS.font(10, .bold))
                        .foregroundStyle(strip.muted ? .white : DS.inkSoft)
                        .frame(width: 22, height: 20)
                        .background(Capsule().fill(strip.muted ? DS.red : DS.pill))
                }
                .buttonStyle(.plain)
                .help(strip.muted ? "Unmute" : "Mute")
            }
            // minden kimenet-gomb látszik (sortöréssel), nem kell görgetni
            FlowChips(spacing: 4) {
                chip("ALL", icon: nil, on: strip.outputs.isEmpty, implied: false, help: "Play on all active outputs") {
                    model.setOutputs(strip, [])
                }
                ForEach(model.devices) { d in
                    let routed = strip.outputs.contains(d.uid)
                    chip(short(model.displayName(d.uid)), icon: d.symbol, on: routed,
                         implied: strip.outputs.isEmpty && model.isActive(d),
                         help: (routed ? "Stop playing on " : "Play on ") + model.displayName(d.uid)) {
                        model.toggleAppOutput(strip, uid: d.uid)
                    }
                }
            }
            .padding(.leading, 21)
        }
        .padding(.horizontal, 7).padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 9).fill(Color.white.opacity(AppTheme.current.palette.menuDark ? 0.06 : 0.28)))
        .opacity(strip.muted ? 0.7 : 1)
        .contentShape(Rectangle())
        .onScrollWheel { dy in model.setFader(strip, strip.fader + Float(dy / 400)) }
        .contextMenu {
            Button(strip.muted ? "Unmute" : "Mute") { model.toggleMute(strip) }
            Divider()
            AppOutputMenuItems(strip: strip, model: model)
            if model.canRemoveApp(strip) {
                Divider()
                Button("Remove App", role: .destructive) { model.removeApp(strip) }
            }
        }
        .help("\(strip.name) · volume \(Fmt.pct(Double(MixerStrip.gain(strip.fader)))) · scroll: volume")
    }

    @ViewBuilder private var icon: some View {
        if let icon = strip.icon { Image(nsImage: icon).resizable() }
        else { Image(systemName: strip.isSystem ? "macwindow" : "app.dashed").foregroundStyle(DS.inkSoft) }
    }

    private func short(_ name: String) -> String {
        let first = name.split(separator: " ").first.map(String.init) ?? name
        return first.count > 12 ? String(first.prefix(11)) + "…" : first
    }

    private func chip(_ text: String, icon: String?, on: Bool, implied: Bool, help: String,
                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 3) {
                if let icon { Image(systemName: icon).font(.system(size: 9, weight: .semibold)) }
                Text(text).font(DS.font(10, .semibold)).lineLimit(1)
            }
            .foregroundStyle(on ? .white : (implied ? DS.ink : DS.inkFaint))
            .padding(.horizontal, 7).frame(height: 20)
            .background(Capsule().fill(on ? color : DS.pill))
            .overlay(Capsule().strokeBorder(implied ? color : .clear, lineWidth: 1.2))
            .animation(.easeOut(duration: 0.15), value: on)
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

private struct MiniDeviceChip: View {
    let device: OutputDevice
    @ObservedObject var model: AppModel

    var body: some View {
        let active = model.isActive(device)
        let main = model.isMain(device)
        Button { if !main { model.toggleOutput(device) } } label: {
            HStack(spacing: 5) {
                MiniOutputDot(live: model.live, uid: device.uid, active: active)
                Image(systemName: device.symbol).font(.system(size: 10, weight: .semibold))
                Text(model.displayName(device.uid)).font(DS.font(11, .semibold)).lineLimit(1)
                if main { Text("MAIN").font(DS.font(8, .bold)).opacity(0.75) }
            }
            .foregroundStyle(active ? .white : DS.inkSoft)
            .padding(.horizontal, 9).frame(height: 24)
            .background(Capsule().fill(active ? DS.knob : DS.pill))
        }
        .buttonStyle(.plain)
        .help(main ? "Main output – always on" : (active ? "Turn off" : "Play here too"))
    }
}

/// Kimenet élő jelzője: zölden világít, ha szól
private struct MiniOutputDot: View {
    @ObservedObject var live: LiveData
    let uid: String
    let active: Bool
    private var dot: Color { AppTheme.current == .studio ? Color(hex: 0x4BE07A) : Studio.green }
    var body: some View {
        let l = Double(min(1, sqrt(live.outputLevels[uid] ?? 0)))
        Circle().fill(active ? dot.opacity(0.35 + 0.65 * l) : DS.inkFaint)
            .frame(width: 7, height: 7)
            .shadow(color: active ? dot.opacity(l) : .clear, radius: 3)
    }
}

private struct MiniLevel: View {
    @ObservedObject var live: LiveData
    let key: String
    let color: Color
    var body: some View {
        let l = CGFloat(min(1, sqrt(Double(live.stripLevels[key] ?? 0))))
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(DS.inkFaint.opacity(0.35))
                Capsule().fill(color).frame(width: g.size.width * l)
            }
        }
        .frame(height: 3)
    }
}

/// Egyszerű sortörő elrendezés (a kimenet-gomboknak)
struct FlowChips: Layout {
    var spacing: CGFloat = 5
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = proposal.width ?? 320
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0 && x + s.width > w { x = 0; y += row + spacing; row = 0 }
            x += s.width + spacing; row = max(row, s.height)
        }
        return CGSize(width: w, height: y + row)
    }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = b.minX, y = b.minY, row: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > b.minX && x + s.width > b.maxX { x = b.minX; y += row + spacing; row = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing; row = max(row, s.height)
        }
    }
}
