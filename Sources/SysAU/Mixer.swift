import SwiftUI

/// Effektválasztó célja: melyik sáv, mit cserél (nil = új hely).
struct PickTarget: Identifiable {
    let id = UUID()
    let strip: MixerStrip
    let replacing: EffectSlot?
}

/// Panel fejléce: ritkított cím + opcionális jobb oldali tartalom
struct PanelHeader<Trailing: View>: View {
    let title: String
    @ViewBuilder var trailing: () -> Trailing
    var body: some View {
        HStack {
            StudioLabel(text: title, color: Studio.text.opacity(0.7), size: 9.5)
            Spacer()
            trailing()
        }
        .padding(.bottom, 2)
    }
}

extension PanelHeader where Trailing == EmptyView {
    init(title: String) { self.init(title: title) { EmptyView() } }
}

// MARK: - Appok: appenként hangerő, némítás, kimenet

struct AppsPanel: View {
    @ObservedObject var model: AppModel

    var body: some View {
        StudioPanel {
            VStack(spacing: 8) {
                PanelHeader(title: "APPS")
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(model.strips) { s in AppRow(strip: s, model: model) }
                    }
                }
                .scrollIndicators(.automatic)
            }
        }
    }
}

struct AppRow: View {
    @ObservedObject var strip: MixerStrip
    @ObservedObject var model: AppModel

    var body: some View {
        HStack(spacing: 10) {
            icon
            VStack(alignment: .leading, spacing: 5) {
                Text(strip.name).font(DS.font(12.5, .semibold)).foregroundStyle(Studio.text)
                    .lineLimit(1).truncationMode(.tail)
                StripBar(live: model.live, key: strip.key).frame(maxWidth: 220)
            }
            .frame(minWidth: 118, maxWidth: .infinity, alignment: .leading)
            Button(strip.muted ? "MUTED" : "MUTE") { model.toggleMute(strip) }
                .buttonStyle(StudioButtonStyle(active: strip.muted, tint: Studio.red, compact: true))
                .frame(width: 50)
                .help(strip.muted ? "Unmute" : "Mute")
            StudioSlider(value: Binding(get: { Double(strip.fader) }, set: { model.setFader(strip, Float($0)) }),
                         defaultValue: Double(MixerStrip.unityFader), dimmed: strip.muted)
                .frame(width: 100)
                .help("Double-click: 100%")
            Text(Fmt.pct(Double(MixerStrip.gain(strip.fader))))
                .font(DS.mono(10, bold: true)).monospacedDigit().foregroundStyle(Studio.text.opacity(0.8))
                .frame(width: 36, alignment: .trailing)
            outputMenu.frame(width: 126)
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .studioRecess()
    }

    @ViewBuilder private var icon: some View {
        if let icon = strip.icon {
            Image(nsImage: icon).resizable().frame(width: 24, height: 24)
        } else {
            Image(systemName: strip.isSystem ? "macwindow" : "app.dashed")
                .font(.system(size: 14, weight: .medium)).foregroundStyle(Studio.textSoft)
                .frame(width: 24, height: 24)
        }
    }

    private var outputName: String {
        if strip.isNoOutput { return "No output" }
        if model.isAllOutputs(strip) { return "All outputs" }
        if model.isAllLiveOutputs(strip) { return "All live outputs" }
        let names = strip.outputs.map { model.displayName($0) }
        switch names.count {
        case 0: return "All outputs"
        case 1: return "Only: " + names[0]
        default: return names.joined(separator: " + ")
        }
    }

    private var outputMenu: some View {
        Menu {
            AppOutputMenuItems(strip: strip, model: model)
        } label: {
            StudioPill(text: outputName, led: !strip.outputs.isEmpty, ledColor: Studio.amber, maxWidth: .infinity)
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        .help(strip.isNoOutput ? "This app plays on no output" : strip.outputs.isEmpty ? "This app plays on all active outputs"
              : "This app plays ONLY on the selected devices. If none of them is on, it plays nowhere.")
    }
}

/// Az app szintje (fader után)
private struct StripBar: View {
    @ObservedObject var live: LiveData
    let key: String
    var body: some View { StudioBar(peak: live.stripLevels[key] ?? 0, height: 4) }
}

// MARK: - AU effektlánc (master és kimenetek)

struct FXChainPanel: View {
    @ObservedObject var strip: MixerStrip
    @ObservedObject var model: AppModel
    @Binding var picker: PickTarget?
    var title: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if let title {
                Text(title.uppercased()).font(DS.font(10, .bold)).tracking(1.4).foregroundStyle(.secondary)
                    .padding(.bottom, 4)
            }
            ForEach(strip.inserts) { slot in
                SlotPill(slot: slot, menu: { slotMenu(slot) }, open: { model.openUI(slot) }, remove: { model.remove(slot, from: strip) })
            }
            Button { picker = PickTarget(strip: strip, replacing: nil) } label: {
                Text("+ AU").font(DS.font(10.5, .semibold)).tracking(0.8)
                    .foregroundStyle(Studio.text.opacity(0.6))
                    .frame(maxWidth: .infinity, minHeight: 26)
                    .background(RoundedRectangle(cornerRadius: 6)
                        .strokeBorder(Studio.text.opacity(0.25), style: StrokeStyle(lineWidth: 1, dash: [3, 3])))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Add an Audio Unit effect (e.g. DAWEKI FX Bundle, EKIDIO RACK)")
        }
    }

    @ViewBuilder
    private func slotMenu(_ slot: EffectSlot) -> some View {
        Button("Edit…") { model.openUI(slot) }
        Button(slot.bypassed ? "Enable" : "Bypass") { slot.bypassed.toggle() }
        Button("Replace…") { picker = PickTarget(strip: strip, replacing: slot) }
        Divider()
        Button("Move Up") { model.moveInsert(slot, in: strip, by: -1) }
            .disabled(strip.inserts.first?.id == slot.id)
        Button("Move Down") { model.moveInsert(slot, in: strip, by: 1) }
            .disabled(strip.inserts.last?.id == slot.id)
        Divider()
        Button("Remove", role: .destructive) { model.remove(slot, from: strip) }
    }
}

/// Effekthely (süllyesztett sor zöld jelzőfénnyel)
private struct SlotPill<M: View>: View {
    @ObservedObject var slot: EffectSlot
    @ViewBuilder let menu: () -> M
    let open: () -> Void
    let remove: () -> Void
    @State private var hoverX = false

    var body: some View {
        HStack(spacing: 0) {
            // be/ki egy kattintással
            Button { slot.bypassed.toggle() } label: {
                Image(systemName: "power").font(.system(size: 10, weight: .bold))
                    .foregroundStyle(slot.bypassed ? Studio.textSoft.opacity(0.6) : Studio.green)
                    .shadow(color: slot.bypassed ? .clear : Studio.green.opacity(0.8), radius: 4)
                    .frame(width: 28, height: 26)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(slot.bypassed ? "Enable" : "Bypass")
            Rectangle().fill(Studio.edge).frame(width: 1, height: 16)
            Button(action: open) {
                HStack {
                    Text(slot.name).font(DS.font(11, .semibold)).lineLimit(1).truncationMode(.tail)
                    Spacer(minLength: 0)
                    Image(systemName: "slider.horizontal.3").font(.system(size: 9, weight: .semibold)).opacity(0.5)
                }
                .padding(.leading, 9).padding(.trailing, 10)
                .frame(maxWidth: .infinity, minHeight: 26)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("\(slot.name) — \(slot.manufacturer)\nClick: plugin window · right-click: replace, reorder, remove")
            Rectangle().fill(Studio.edge).frame(width: 1, height: 16)
            Button(action: remove) {
                Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
                    .foregroundStyle(hoverX ? Studio.red : Studio.textSoft.opacity(0.7))
                    .frame(width: 26, height: 26)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hoverX = $0 }
            .help("Remove effect")
        }
        .foregroundStyle(slot.bypassed ? Studio.textSoft : Studio.text)
        .studioRecess(6)
        .contextMenu { menu() }
    }
}

// MARK: - Kimenetek: több eszköz egyszerre, késleltetés, szint, AU lánc, mért szinkron

struct OutputsPanel: View {
    @ObservedObject var model: AppModel
    @Binding var picker: PickTarget?

    var body: some View {
        StudioPanel {
            VStack(spacing: 8) {
                PanelHeader(title: "OUTPUTS") {
                    Text("\(model.activeOutputs.count) / \(RenderCore.maxOutputs)")
                        .font(DS.mono(10.5)).foregroundStyle(Studio.textSoft)
                }
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(sortedDevices) { d in OutputRow(device: d, model: model, picker: $picker) }
                    }
                }
                .scrollIndicators(.automatic)
                if let msg = model.syncMessage {
                    Text(msg).font(DS.font(10.5, .medium)).foregroundStyle(Studio.text.opacity(0.85))
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                HStack {
                    Button(model.syncing ? "MEASURING…" : "AUTO SYNC") { model.measureSync() }
                        .buttonStyle(StudioButtonStyle(active: model.syncing, tint: Studio.blue, compact: true))
                        .disabled(model.syncing || !model.isRunning || model.activeOutputs.count < 2)
                        .help("Each output plays a short click in turn, the Mac's microphone listens and sets the delays. Sit where you usually listen and keep quiet. Fine-tune with the slider afterwards.")
                    Spacer()
                }
            }
        }
        .frame(width: 290)
    }

    /// Elöl a fő, utána a többi aktív kimenet (sorrendben), végül a kikapcsoltak
    private var sortedDevices: [OutputDevice] {
        let active = model.activeOutputs
        return active + model.devices.filter { d in !active.contains { $0.uid == d.uid } }
    }
}

private struct OutputRow: View {
    let device: OutputDevice
    @ObservedObject var model: AppModel
    @Binding var picker: PickTarget?

    var body: some View {
        let active = model.isActive(device)
        let main = model.isMain(device)
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Button { model.toggleOutput(device) } label: {
                    StudioLED(on: active, size: 10)
                        .padding(3)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(main)
                .help(main ? "The main output is always on" : (active ? "Turn off" : "Turn on: play here too"))
                Image(systemName: device.symbol).font(.system(size: 12, weight: .medium)).foregroundStyle(Studio.textSoft).frame(width: 16)
                Text(device.name).font(DS.font(11.5, .semibold)).foregroundStyle(active ? Studio.text : Studio.textSoft)
                    .lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 4)
                if main {
                    Text("MAIN").font(DS.font(9, .bold)).tracking(1.2).foregroundStyle(Studio.blue)
                        .shadow(color: Studio.blue.opacity(0.8), radius: 4)
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .overlay(Capsule().strokeBorder(Studio.blue.opacity(0.6), lineWidth: 1))
                        .help("Main output: provides the clock; its volume is the macOS volume")
                } else {
                    Button("MAIN") { model.makeMain(device) }
                        .font(DS.font(9, .bold)).tracking(1.2)
                        .buttonStyle(.plain).foregroundStyle(Studio.textSoft.opacity(0.7))
                        .help("Make this the main output")
                }
            }
            if active {
                OutputBar(live: model.live, uid: device.uid)
                trimRow(label: "DELAY", value: model.trim(device.uid).delayMs, range: 0...model.maxDelayMs,
                        text: "\(Int(model.trim(device.uid).delayMs.rounded())) ms", tint: Studio.blue) { model.setDelay(device.uid, ms: $0) }
                    .help("Delay: delay the faster device so it plays in sync with the slower one (e.g. Bluetooth). Double-click: 0")
                trimRow(label: "LEVEL", value: model.trim(device.uid).level, range: 0...1,
                        text: Fmt.pct(model.trim(device.uid).level), defaultValue: 1) { model.setLevel(device.uid, $0) }
                if let strip = model.outputStrip(device.uid) {
                    OutputFXButton(strip: strip, model: model, picker: $picker, title: device.name)
                }
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .studioRecess()
        .opacity(active ? 1 : 0.75)
        .contextMenu {
            if !main { Button("Make Main Output") { model.makeMain(device) } }
            if active { Button("Reset Delay") { model.setDelay(device.uid, ms: 0) } }
            Button("Rename…") { model.renamingUID = device.uid }
        }
    }

    private func trimRow(label: String, value: Double, range: ClosedRange<Double>, text: String,
                         defaultValue: Double = 0, tint: Color = Studio.green,
                         set: @escaping (Double) -> Void) -> some View {
        HStack(spacing: 10) {
            StudioLabel(text: label, size: 8).frame(width: 36, alignment: .leading)
            StudioSlider(value: Binding(get: { value }, set: set), range: range, defaultValue: defaultValue, tint: tint)
            Text(text).font(DS.mono(9.5, bold: true)).monospacedDigit().foregroundStyle(Studio.text.opacity(0.8))
                .frame(width: 46, alignment: .trailing)
        }
    }
}

/// A kimenet AU láncának gombja (popover az effekthelyekkel)
private struct OutputFXButton: View {
    @ObservedObject var strip: MixerStrip
    @ObservedObject var model: AppModel
    @Binding var picker: PickTarget?
    let title: String
    @State private var show = false

    var body: some View {
        HStack(spacing: 10) {
            StudioLabel(text: "FX", size: 8).frame(width: 36, alignment: .leading)
            ChainPowerButton(strip: strip, what: "Output")
            Button { show.toggle() } label: {
                StudioPill(text: strip.inserts.isEmpty ? "+ AU" : strip.inserts.map(\.name).joined(separator: " → "),
                           led: strip.inserts.contains { !$0.bypassed }, maxWidth: .infinity)
            }
            .buttonStyle(.plain)
            .help("Audio Unit effects for this output (e.g. an EQ for the speaker)")
            .popover(isPresented: $show, arrowEdge: .leading) {
                FXChainPanel(strip: strip, model: model, picker: $picker, title: title)
                    .padding(14).frame(width: 260)
            }
        }
    }
}

private struct OutputBar: View {
    @ObservedObject var live: LiveData
    let uid: String
    var body: some View { StudioBar(peak: live.outputLevels[uid] ?? 0, height: 3) }
}

/// Egy AU lánc összes effektjének be/ki kapcsolója (csak ha van effekt)
struct ChainPowerButton: View {
    @ObservedObject var strip: MixerStrip
    var what = "Chain"

    var body: some View {
        if !strip.inserts.isEmpty {
            let on = strip.inserts.contains { !$0.bypassed }
            Button {
                for slot in strip.inserts { slot.bypassed = on }
            } label: {
                Image(systemName: "power").font(.system(size: 10, weight: .bold))
                    .foregroundStyle(on ? Studio.green : Studio.textSoft.opacity(0.6))
                    .shadow(color: on ? Studio.green.opacity(0.8) : .clear, radius: 4)
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(Studio.recess))
                    .overlay(Circle().strokeBorder(Studio.edge, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .help(on ? "\(what): bypass all effects" : "\(what): enable effects")
        }
    }
}
