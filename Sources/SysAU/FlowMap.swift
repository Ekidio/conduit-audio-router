import SwiftUI

// MARK: - Középső panel: hangút-térkép (appok → MIX → eszközök) vagy részletes app-lista

struct CenterPanel: View {
    @ObservedObject var model: AppModel
    @Binding var picker: PickTarget?
    @AppStorage("centerMode") private var mode = "map"

    var body: some View {
        StudioPanel {
            VStack(spacing: 8) {
                PanelHeader(title: mode == "map" ? "ROUTING" : "APPS") {
                    HStack(spacing: 4) {
                        Button("MAP") { mode = "map" }
                            .buttonStyle(StudioButtonStyle(active: mode == "map", tint: Studio.blue, compact: true))
                        Button("LIST") { mode = "list" }
                            .buttonStyle(StudioButtonStyle(active: mode == "list", tint: Studio.blue, compact: true))
                    }
                }
                if mode == "map" {
                    FlowMap(model: model, picker: $picker)
                } else {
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
}

// MARK: - Elrendezés

private struct FlowLayout {
    var apps: [String: CGPoint] = [:]
    var devices: [String: CGPoint] = [:]
    var appSize = CGSize(width: 132, height: 30)
    var deviceRadius: CGFloat = 24

    init(size: CGSize, appKeys: [String], deviceUIDs: [String]) {
        let w = size.width, h = size.height
        appSize.width = min(200, max(140, w * 0.36))
        let aStep = appKeys.isEmpty ? 0 : min(46, h / CGFloat(appKeys.count))
        appSize.height = min(30, max(20, aStep - 6))
        let aTop = (h - aStep * CGFloat(appKeys.count)) / 2 + aStep / 2
        for (i, k) in appKeys.enumerated() {
            apps[k] = CGPoint(x: appSize.width / 2 + 12, y: aTop + CGFloat(i) * aStep)
        }
        let dStep = deviceUIDs.isEmpty ? 0 : min(104, h / CGFloat(deviceUIDs.count))
        deviceRadius = min(24, max(15, (dStep - 40) / 2))
        let dTop = (h - dStep * CGFloat(deviceUIDs.count)) / 2 + dStep / 2 - 8
        for (i, u) in deviceUIDs.enumerated() {
            devices[u] = CGPoint(x: w - 72, y: dTop + CGFloat(i) * dStep)
        }
    }
}

/// Appok saját színe (stabil: a kulcsból számolva, nem a sorrendből)
enum FlowColors {
    static let palette: [Color] = [
        Color(hex: 0x4AAEFF), Color(hex: 0xE7B23C), Color(hex: 0xE45FA8), Color(hex: 0x9B7BFF),
        Color(hex: 0x2FD1C5), Color(hex: 0xFF8A3D), Color(hex: 0xB5E04A), Color(hex: 0xFF5D5D),
    ]
    /// Kulcsonként szín: a kulcs hash-e szerinti szín, ütközésnél a következő szabad
    static func assign(_ keys: [String]) -> [String: Color] {
        var used = Set<Int>(), out: [String: Color] = [:]
        for k in keys {
            var h: UInt32 = 2166136261
            for b in k.utf8 { h = (h ^ UInt32(b)) &* 16777619 }
            var i = Int(h % UInt32(palette.count))
            if used.count < palette.count { while used.contains(i) { i = (i + 1) % palette.count } }
            used.insert(i); out[k] = palette[i]
        }
        return out
    }
}

// MARK: - Térkép: minden app közvetlenül az eszközökhöz kötve

struct FlowMap: View {
    @ObservedObject var model: AppModel
    @Binding var picker: PickTarget?
    @State private var dragKey: String?
    @State private var dragPoint: CGPoint = .zero

    /// Elöl a fő, utána a többi aktív, végül a kikapcsolt eszközök
    private var devices: [OutputDevice] {
        let active = model.activeOutputs
        return active + model.devices.filter { d in !active.contains { $0.uid == d.uid } }
    }

    var body: some View {
        GeometryReader { geo in
            let devs = devices
            let layout = FlowLayout(size: geo.size, appKeys: model.strips.map(\.key), deviceUIDs: devs.map(\.uid))
            let target = dragKey == nil ? nil : hitTest(dragPoint, layout)
            let colors = FlowColors.assign(model.strips.map(\.key))
            ZStack {
                FlowLinks(live: model.live, links: links(layout, colors),
                          drag: dragLine(layout), dragColor: dragKey.flatMap { colors[$0] } ?? Studio.text,
                          dropTarget: target.flatMap { layout.devices[$0] })
                ForEach(model.strips) { s in
                    if let p = layout.apps[s.key] {
                        AppNode(strip: s, model: model, size: layout.appSize, routedName: routedName(s),
                                color: colors[s.key] ?? Studio.blue)
                            .position(p)
                            .gesture(drag(for: s, layout))
                    }
                }
                ForEach(devs) { d in
                    if let p = layout.devices[d.uid] {
                        DeviceNode(device: d, model: model, radius: layout.deviceRadius, highlighted: target == d.uid)
                            .position(p)
                    }
                }
            }
            .coordinateSpace(name: "flow")
        }
        .studioRecess()
        .overlay(alignment: .bottomLeading) {
            Text(dragKey == nil ? "Drag an app onto a device: plays only there · SHIFT + drag: add another output · drop on empty space: everywhere" :
                    "Drop on a device: plays only there (SHIFT: add / remove) · on empty space: everywhere")
                .font(DS.font(9.5)).foregroundStyle(Studio.textSoft.opacity(0.75))
                .padding(8)
                .allowsHitTesting(false)
        }
    }

    // MARK: Összeköttetések

    private func links(_ l: FlowLayout, _ colors: [String: Color]) -> [FlowLink] {
        let active = model.activeOutputs.map(\.uid)
        // app → célok
        var pairs: [(MixerStrip, String)] = []
        for s in model.strips where s.key != dragKey {
            let routed = s.outputs.filter { l.devices[$0] != nil }
            for uid in (s.outputs.isEmpty ? active : routed) where l.devices[uid] != nil { pairs.append((s, uid)) }
        }
        // a beérkező vonalak szétterítése az eszköz bal ívén
        var incoming: [String: [String]] = [:]
        for (s, uid) in pairs { incoming[uid, default: []].append(s.key) }
        let half = l.appSize.width / 2
        return pairs.compactMap { s, uid in
            guard let a = l.apps[s.key], let d = l.devices[uid], let list = incoming[uid],
                  let i = list.firstIndex(of: s.key) else { return nil }
            let n = CGFloat(list.count)
            let step = min(0.42, 1.3 / n)
            let ang = CGFloat.pi + (CGFloat(i) - (n - 1) / 2) * step
            let r = l.deviceRadius + 3
            return FlowLink(from: CGPoint(x: a.x + half, y: a.y),
                            to: CGPoint(x: d.x + r * cos(ang), y: d.y + r * sin(ang)),
                            color: colors[s.key] ?? Studio.blue, key: s.key,
                            active: !s.muted && model.isRunning && active.contains(uid))
        }
    }

    private func dragLine(_ l: FlowLayout) -> (CGPoint, CGPoint)? {
        guard let k = dragKey, let a = l.apps[k] else { return nil }
        return (CGPoint(x: a.x + l.appSize.width / 2, y: a.y), dragPoint)
    }

    // MARK: Húzás: app → eszköz (csak ott) · üres helyre (mindenhol)

    private func hitTest(_ p: CGPoint, _ l: FlowLayout) -> String? {
        for (uid, d) in l.devices where hypot(p.x - d.x, p.y - d.y) < l.deviceRadius + 22 { return uid }
        return nil
    }

    private func drag(for s: MixerStrip, _ l: FlowLayout) -> some Gesture {
        DragGesture(minimumDistance: 6, coordinateSpace: .named("flow"))
            .onChanged { v in dragKey = s.key; dragPoint = v.location }
            .onEnded { v in
                defer { dragKey = nil }
                let target = hitTest(v.location, l)
                if NSEvent.modifierFlags.contains(.shift) {
                    // SHIFT: még egy kimenet (ha már be van kötve: kiveszi)
                    if let target { model.toggleAppOutput(s, uid: target) }
                } else if let target {
                    if s.outputs != [target] { model.setOutputs(s, [target]) }
                } else if !s.outputs.isEmpty {
                    model.setOutputs(s, [])
                }
            }
    }

    private func routedName(_ s: MixerStrip) -> String? {
        guard !s.outputs.isEmpty else { return nil }
        if s.isNoOutput { return "No output" }
        return s.outputs.map { uid in model.devices.first { $0.uid == uid }?.name ?? "?" }.joined(separator: " + ")
    }
}

// MARK: - Áramló vonalak (Canvas, 60 fps)

private struct FlowLink {
    let from: CGPoint
    let to: CGPoint
    let color: Color
    let key: String
    let active: Bool
}

private struct FlowLinks: View {
    @ObservedObject var live: LiveData
    let links: [FlowLink]
    let drag: (CGPoint, CGPoint)?
    let dragColor: Color
    let dropTarget: CGPoint?

    var body: some View {
        TimelineView(.animation) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            Canvas { ctx, _ in
                for l in links {
                    let path = curve(l.from, l.to)
                    let level = CGFloat(min(1, sqrt(Double(live.stripLevels[l.key] ?? 0))))
                    guard l.active else {
                        ctx.stroke(path, with: .color(l.color.opacity(0.25)),
                                   style: StrokeStyle(lineWidth: 1.2, lineCap: .round, dash: [3, 5]))
                        continue
                    }
                    // sín
                    ctx.stroke(path, with: .color(l.color.opacity(0.22 + 0.2 * level)), lineWidth: 2)
                    // áramló hang: csak ha szól valami
                    if level > 0.02 {
                        var glow = ctx
                        glow.addFilter(.shadow(color: l.color.opacity(0.9), radius: 3))
                        glow.stroke(path, with: .color(l.color.opacity(0.45 + 0.55 * level)),
                                    style: StrokeStyle(lineWidth: 2.6 + 1.4 * level, lineCap: .round,
                                                       dash: [2, 9], dashPhase: CGFloat(-t * 34)))
                    }
                }
                if let (a, b) = drag {
                    let path = curve(a, b)
                    ctx.stroke(path, with: .color(dragColor),
                               style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [5, 5], dashPhase: CGFloat(-t * 30)))
                    ctx.fill(Path(ellipseIn: CGRect(x: b.x - 4, y: b.y - 4, width: 8, height: 8)), with: .color(dragColor))
                }
                if let p = dropTarget {
                    let r = 34 + 4 * sin(t * 6)
                    ctx.stroke(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)),
                               with: .color(Studio.text.opacity(0.5)), lineWidth: 1.5)
                }
            }
        }
        .allowsHitTesting(false)
    }

    private func curve(_ a: CGPoint, _ b: CGPoint) -> Path {
        var p = Path()
        p.move(to: a)
        let dx = max(30, abs(b.x - a.x) * 0.5)
        p.addCurve(to: b, control1: CGPoint(x: a.x + dx, y: a.y), control2: CGPoint(x: b.x - dx, y: b.y))
        return p
    }
}

// MARK: - Csomópontok

private struct AppNode: View {
    @ObservedObject var strip: MixerStrip
    @ObservedObject var model: AppModel
    let size: CGSize
    let routedName: String?
    let color: Color

    var body: some View {
        HStack(spacing: 7) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 3, height: size.height - 12)
                .shadow(color: color.opacity(0.8), radius: 3)
            icon
            Text(strip.name).font(DS.font(size.height < 26 ? 10.5 : 11.5, .semibold))
                .foregroundStyle(strip.muted ? Studio.textSoft : Studio.text)
                .lineLimit(1).truncationMode(.tail)
            Spacer(minLength: 0)
            if strip.isNoOutput {
                Image(systemName: "nosign").font(.system(size: 9, weight: .bold)).foregroundStyle(Studio.textSoft)
            } else if routedName != nil {
                Image(systemName: "arrow.right.to.line").font(.system(size: 9, weight: .bold)).foregroundStyle(color)
            }
            Button { model.toggleMute(strip) } label: {
                Text("M").font(DS.font(9, .bold))
                    .foregroundStyle(strip.muted ? .white : Studio.textSoft)
                    .frame(width: 18, height: 16)
                    .background(RoundedRectangle(cornerRadius: 4).fill(strip.muted ? Studio.red : Studio.recess))
                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Studio.edge, lineWidth: 1))
                    .shadow(color: strip.muted ? Studio.red.opacity(0.7) : .clear, radius: 3)
            }
            .buttonStyle(.plain)
            .help(strip.muted ? "Unmute" : "Mute")
        }
        .padding(.leading, 6).padding(.trailing, 8)
        .frame(width: size.width, height: size.height)
        .background(RoundedRectangle(cornerRadius: 7).fill(Studio.panelTop))
        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(border, lineWidth: 1))
        .opacity(strip.muted ? 0.75 : 1)
        .contentShape(Rectangle())
        .contextMenu {
            Button(strip.muted ? "Unmute" : "Mute") { model.toggleMute(strip) }
            Divider()
            AppOutputMenuItems(strip: strip, model: model)
        }
        .help((strip.isNoOutput ? "No output: plays on no device" : routedName.map { "Plays only on: \($0)" } ?? "Plays on all active outputs") +
              " · drag onto a device (SHIFT: add another), or onto empty space (everywhere)")
    }

    private var border: Color {
        if strip.muted { return Studio.red.opacity(0.5) }
        if strip.isNoOutput { return Studio.textSoft.opacity(0.35) }
        return color.opacity(routedName != nil ? 0.75 : 0.3)
    }

    @ViewBuilder private var icon: some View {
        let s = size.height - 10
        if let icon = strip.icon {
            Image(nsImage: icon).resizable().frame(width: s, height: s)
        } else {
            Image(systemName: strip.isSystem ? "macwindow" : "app.dashed")
                .font(.system(size: s * 0.6, weight: .medium)).foregroundStyle(Studio.textSoft)
                .frame(width: s, height: s)
        }
    }
}

private struct DeviceNode: View {
    let device: OutputDevice
    @ObservedObject var model: AppModel
    let radius: CGFloat
    let highlighted: Bool

    var body: some View {
        let active = model.isActive(device)
        let main = model.isMain(device)
        let delay = Int(model.trim(device.uid).delayMs.rounded())
        ZStack {
                if active { DevicePulse(live: model.live, uid: device.uid, radius: radius) }
                Circle().fill(Studio.panelTop)
                Circle().strokeBorder(highlighted ? Studio.text : (active ? Studio.green : Studio.textSoft.opacity(0.4)),
                                      lineWidth: highlighted ? 2.5 : 1.5)
                    .shadow(color: active ? Studio.green.opacity(0.6) : .clear, radius: 4)
                Image(systemName: device.symbol)
                    .font(.system(size: radius * 0.72, weight: .medium))
                    .foregroundStyle(active ? Studio.text : Studio.textSoft.opacity(0.6))
                if main {
                    Text("MAIN").font(DS.font(7.5, .bold)).foregroundStyle(Studio.blue)
                        .padding(.horizontal, 4).padding(.vertical, 1)
                        .background(Capsule().fill(Studio.recess))
                        .overlay(Capsule().strokeBorder(Studio.blue.opacity(0.6), lineWidth: 1))
                        .offset(y: -radius - 2)
                }
            }
        .frame(width: radius * 2, height: radius * 2)
        .overlay(alignment: .top) {
          VStack(spacing: 2) {
            Text(device.name).font(DS.font(10, .semibold))
                .foregroundStyle(active ? Studio.text : Studio.textSoft)
                .lineLimit(1).truncationMode(.tail).frame(maxWidth: 110)
            if active {
                Text(delay > 0 ? "\(delay) ms" : "0 ms").font(DS.mono(9, bold: true))
                    .foregroundStyle(delay > 0 ? Studio.blue : Studio.textSoft.opacity(0.7))
            }
          }
          .frame(width: 116)
          .offset(y: radius * 2 + 3)
          .allowsHitTesting(false)
        }
        .opacity(active ? 1 : 0.7)
        .contentShape(Rectangle())
        .onTapGesture { if !main { model.toggleOutput(device) } }
        .contextMenu {
            if !main { Button(active ? "Turn Off" : "Turn On") { model.toggleOutput(device) } }
            if !main { Button("Make Main Output") { model.makeMain(device) } }
            if active { Button("Reset Delay") { model.setDelay(device.uid, ms: 0) } }
        }
        .help(main ? "Main output – always on" : (active ? "Click: turn off" : "Click: play here too"))
    }
}

private struct DevicePulse: View {
    @ObservedObject var live: LiveData
    let uid: String
    let radius: CGFloat
    var body: some View {
        let l = CGFloat(min(1, sqrt(Double(live.outputLevels[uid] ?? 0))))
        Circle().fill(Studio.green.opacity(0.08 + 0.22 * l))
            .frame(width: radius * 2 + 8 + 14 * l, height: radius * 2 + 8 + 14 * l)
            .blur(radius: 4)
            .animation(.easeOut(duration: 0.12), value: l)
    }
}

/// Az app kimeneteinek menüje: „mindenhol”, vagy tetszőleges eszközök (pipával, többet is lehet)
struct AppOutputMenuItems: View {
    @ObservedObject var strip: MixerStrip
    @ObservedObject var model: AppModel

    var body: some View {
        Toggle("All Outputs (every known device)", isOn: Binding(get: { model.isAllOutputs(strip) },
                                                                 set: { if $0 { model.setAllOutputs(strip) } }))
        Toggle("All Live Outputs (only the ones on now)", isOn: Binding(get: { model.isAllLiveOutputs(strip) },
                                                                        set: { if $0 { model.setAllLiveOutputs(strip) } }))
        Toggle("No Output", isOn: Binding(get: { strip.isNoOutput },
                                                               set: { if $0 { model.setOutputs(strip, [MixerStrip.noOutput]) } }))
        Divider()
        Section("Only these (multiple allowed)") {
            ForEach(model.devices) { d in
                Toggle(d.name, isOn: Binding(get: { strip.outputs.contains(d.uid) },
                                             set: { _ in model.toggleAppOutput(strip, uid: d.uid) }))
            }
        }
    }
}
