import SwiftUI

// MARK: - Stúdiós monitor-kontroller stílus: palaszürke panelek, krómgyűrűs gomb, fénylő ívek, szögletes gombok

enum Studio {
    static let window = Color(hex: 0x15181E)
    static let panelTop = Color(hex: 0x2F3440)
    static let panelBottom = Color(hex: 0x242832)
    static let recess = Color(hex: 0x1B1E25)
    static let edge = Color(hex: 0x0C0E12)
    static let text = Color(hex: 0xD3D7DF)
    static let textSoft = Color(hex: 0x8C93A0)
    static let green = Color(hex: 0x23C25A)
    static let blue = Color(hex: 0x4AAEFF)
    static let red = Color(hex: 0xE5413A)
    static let amber = Color(hex: 0xE7B23C)
}

/// Determinisztikus álvéletlen (textúrák, teszt-hangok zajmintái)
struct SeededRandom {
    var state: UInt64
    init(seed: UInt64) { state = seed | 1 }
    mutating func next(_ lo: Float, _ hi: Float) -> Float {
        state ^= state << 13; state ^= state >> 7; state ^= state << 17
        return lo + Float(state % 10_000) / 10_000 * (hi - lo)
    }
}

/// Domború panel (lekerekített, felül halvány fény, sötét perem)
struct StudioPanel<Content: View>: View {
    var padding: CGFloat = 14
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .padding(padding)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(LinearGradient(colors: [Studio.panelTop, Studio.panelBottom], startPoint: .top, endPoint: .bottom))
                    .shadow(color: .black.opacity(0.5), radius: 6, y: 3)
            )
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Studio.edge, lineWidth: 1))
            .overlay(RoundedRectangle(cornerRadius: 12).inset(by: 1)
                .strokeBorder(LinearGradient(colors: [.white.opacity(0.09), .clear], startPoint: .top, endPoint: .center), lineWidth: 1))
    }
}

/// Süllyesztett mező (sorok, kijelzők)
struct StudioRecess: ViewModifier {
    var radius: CGFloat = 8
    func body(content: Content) -> some View {
        content
            .background(RoundedRectangle(cornerRadius: radius).fill(Studio.recess))
            .overlay(RoundedRectangle(cornerRadius: radius)
                .strokeBorder(LinearGradient(colors: [.black.opacity(0.7), .white.opacity(0.06)], startPoint: .top, endPoint: .bottom), lineWidth: 1))
    }
}

extension View {
    func studioRecess(_ radius: CGFloat = 8) -> some View { modifier(StudioRecess(radius: radius)) }
}

/// Kis, ritkított felirat
struct StudioLabel: View {
    let text: String
    var color: Color = Studio.textSoft
    var size: CGFloat = 8.5
    var body: some View {
        Text(text).font(DS.font(size, .bold)).tracking(1.5).foregroundStyle(color).lineLimit(1).fixedSize()
    }
}

/// Fénylő cím (mint egy neon felirat)
struct GlowTitle: View {
    let text: String
    var size: CGFloat = 26
    var color: Color = Studio.blue
    var body: some View {
        Text(text).font(DS.font(size, .medium)).tracking(0.5)
            .foregroundStyle(LinearGradient(colors: [color.opacity(0.95), color.opacity(0.7)], startPoint: .top, endPoint: .bottom))
            .shadow(color: color.opacity(0.7), radius: 6)
    }
}

// MARK: - Gombok

/// Szögletes stúdiógomb (DIM/MUTE-szerű); `active` = világító felirat és perem
struct StudioButtonStyle: ButtonStyle {
    var active = false
    var tint: Color = Studio.green
    var large = false
    var compact = false

    func makeBody(configuration: Configuration) -> some View {
        let h: CGFloat = large ? 30 : (compact ? 22 : 26)
        return configuration.label
            .font(DS.font(large ? 13 : (compact ? 9.5 : 11), .semibold)).tracking(compact ? 0.6 : 1)
            .foregroundStyle(active ? tint : Studio.text.opacity(0.85))
            .shadow(color: active ? tint.opacity(0.8) : .clear, radius: 5)
            .padding(.horizontal, large ? 16 : (compact ? 9 : 12))
            .fixedSize()
            .frame(height: h)
            .background(RoundedRectangle(cornerRadius: 4)
                .fill(LinearGradient(colors: configuration.isPressed ? [Color(hex: 0x1B1E23), Color(hex: 0x23262C)]
                                                                      : [Color(hex: 0x30343C), Color(hex: 0x202329)],
                                     startPoint: .top, endPoint: .bottom)))
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(active ? tint.opacity(0.7) : Studio.edge, lineWidth: 1))
            .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.08)).frame(height: 1).padding(.horizontal, 3).padding(.top, 1) }
            .shadow(color: .black.opacity(0.5), radius: 2, y: 1.5)
    }
}

/// Lekerekített legördülő „pirula” jelzőfénnyel (mint egy IN/OUT választó)
struct StudioPill: View {
    let text: String
    var led: Bool? = nil
    var ledColor: Color = Studio.green
    var maxWidth: CGFloat? = nil

    var body: some View {
        HStack(spacing: 8) {
            if let led { StudioLED(on: led, color: ledColor) }
            Text(text).font(DS.font(11, .semibold)).lineLimit(1).truncationMode(.tail)
            if maxWidth != nil { Spacer(minLength: 0) }
            Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).opacity(0.75)
        }
        .foregroundStyle(Studio.text)
        .padding(.horizontal, 10)
        .frame(maxWidth: maxWidth, minHeight: 24)
        .background(Capsule().fill(LinearGradient(colors: [Color(hex: 0x262A32), Color(hex: 0x1A1D23)], startPoint: .top, endPoint: .bottom)))
        .overlay(Capsule().strokeBorder(Studio.edge, lineWidth: 1))
        .overlay(Capsule().inset(by: 1).strokeBorder(.white.opacity(0.05), lineWidth: 1))
        .contentShape(Capsule())
    }
}

struct StudioLED: View {
    let on: Bool
    var color: Color = Studio.green
    var size: CGFloat = 9
    var body: some View {
        Circle()
            .fill(on ? AnyShapeStyle(RadialGradient(colors: [.white.opacity(0.9), color, color.opacity(0.6)],
                                                    center: UnitPoint(x: 0.4, y: 0.35), startRadius: 0, endRadius: size * 0.6))
                     : AnyShapeStyle(Color(hex: 0x111317)))
            .frame(width: size, height: size)
            .overlay(Circle().strokeBorder(.black.opacity(0.6), lineWidth: 0.5))
            .shadow(color: on ? color.opacity(0.9) : .clear, radius: 4)
    }
}

/// Kerek bekapcsoló (fénylő gyűrű)
struct StudioPowerButton: View {
    let on: Bool
    var size: CGFloat = 58
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle().fill(RadialGradient(colors: [Color(hex: 0x273548), Color(hex: 0x10151C)], center: .center, startRadius: 0, endRadius: size / 2))
                Circle().strokeBorder(Studio.edge, lineWidth: 2)
                Circle().inset(by: 5).strokeBorder(on ? Studio.blue : Color(hex: 0x3A404B), lineWidth: 2)
                    .shadow(color: on ? Studio.blue : .clear, radius: 6)
                Image(systemName: "power").font(.system(size: size * 0.32, weight: .semibold))
                    .foregroundStyle(on ? Studio.blue : Color(hex: 0x5B6270))
                    .shadow(color: on ? Studio.blue.opacity(0.9) : .clear, radius: 5)
            }
            .frame(width: size, height: size)
            .shadow(color: .black.opacity(0.6), radius: 4, y: 2)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Nagy hangerőgomb: krómgyűrű, fekete sapka, külső zöld ív (érték), belső kék ív (élő szint)

struct StudioBigKnob: View {
    @Binding var value: Double
    @ObservedObject var live: LiveData
    var size: CGFloat = 250
    var defaultValue: Double = 0.5
    /// bekapcsolás pillanata: az érték-ív egyszer körbefut, majd visszaáll (rack-indulás)
    var boot: Date? = nil
    @State private var start: Double?
    @State private var sweep: Double?

    private static let sweep = 0.75   // 270°

    var body: some View {
        let peak = Double(max(live.left, live.right))
        let db = 20 * log10(max(peak, 1e-6))
        let level = min(max((db + 60) / 60, 0), 1)
        ZStack {
            // külső pálya + zöld érték-ív
            arc(1, color: Color.black.opacity(0.45), width: 5, inset: 4)
            arc(sweep ?? value, color: Studio.green, width: 5, inset: 4).shadow(color: Studio.green.opacity(0.8), radius: 5)
            // belső pálya + kék szint-ív
            arc(1, color: Color.black.opacity(0.35), width: 3.5, inset: 22)
            arc(level, color: Studio.blue, width: 3.5, inset: 22).shadow(color: Studio.blue.opacity(0.9), radius: 6)
                .animation(.linear(duration: 0.05), value: level)
            // krómgyűrű
            Circle()
                .fill(AngularGradient(colors: [Color(hex: 0xF4F5F7), Color(hex: 0x8D9199), Color(hex: 0xE6E8EC), Color(hex: 0x6E727A),
                                               Color(hex: 0xF4F5F7), Color(hex: 0x9A9EA6), Color(hex: 0xF4F5F7)], center: .center))
                .frame(width: size * 0.64, height: size * 0.64)
                .overlay(Circle().strokeBorder(.black.opacity(0.5), lineWidth: 1))
                .shadow(color: .black.opacity(0.7), radius: 12, y: 8)
            // fekete sapka
            Circle()
                .fill(RadialGradient(colors: [Color(hex: 0x2C2F35), Color(hex: 0x121316)], center: UnitPoint(x: 0.45, y: 0.35),
                                     startRadius: 0, endRadius: size * 0.3))
                .frame(width: size * 0.52, height: size * 0.52)
                .overlay(Circle().strokeBorder(LinearGradient(colors: [.white.opacity(0.12), .black.opacity(0.6)], startPoint: .top, endPoint: .bottom), lineWidth: 1.5))
            // mutató
            Capsule().fill(Color(hex: 0xC9CDD4))
                .frame(width: size * 0.08, height: 3)
                .offset(x: size * 0.19)
                .rotationEffect(.degrees(135 + 270 * (sweep ?? value)))
        }
        .frame(width: size, height: size)
        .onChange(of: boot) { _, b in if b != nil { runSweep() } }
        .onAppear { if let boot, Date().timeIntervalSince(boot) < 0.5 { runSweep() } }
        .contentShape(Circle())
        .gesture(DragGesture(minimumDistance: 1)
            .onChanged { g in
                if start == nil { start = value }
                value = min(max((start ?? value) - g.translation.height / 300, 0), 1)
            }
            .onEnded { _ in start = nil })
        .simultaneousGesture(TapGesture(count: 2).onEnded { value = defaultValue })
        .onScrollWheel { dy in value = min(max(value + dy / 400, 0), 1) }
    }

    private func runSweep() {
        sweep = 0
        withAnimation(.easeOut(duration: 0.45)) { sweep = 1 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            withAnimation(.spring(response: 0.55, dampingFraction: 0.8)) { sweep = value }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { sweep = nil }
        }
    }

    private func arc(_ t: Double, color: Color, width: CGFloat, inset: CGFloat) -> some View {
        Circle().inset(by: inset)
            .trim(from: 0, to: Self.sweep * min(max(t, 0), 1))
            .stroke(color, style: StrokeStyle(lineWidth: width, lineCap: .round))
            .rotationEffect(.degrees(135))
    }
}

/// Kis krómgomb (balansz)
struct StudioSmallKnob: View {
    @Binding var value: Double
    var range: ClosedRange<Double> = -1...1
    var size: CGFloat = 40
    var defaultValue: Double = 0
    @State private var start: Double?

    private var t: Double { (value - range.lowerBound) / (range.upperBound - range.lowerBound) }

    var body: some View {
        ZStack {
            Circle()
                .fill(AngularGradient(colors: [Color(hex: 0xF0F1F3), Color(hex: 0x7E828A), Color(hex: 0xE2E4E8), Color(hex: 0x6A6E76), Color(hex: 0xF0F1F3)], center: .center))
                .frame(width: size, height: size)
            Circle()
                .fill(RadialGradient(colors: [Color(hex: 0x2C2F35), Color(hex: 0x121316)], center: .center, startRadius: 0, endRadius: size * 0.35))
                .frame(width: size * 0.62, height: size * 0.62)
            Capsule().fill(Color(hex: 0xC9CDD4)).frame(width: size * 0.16, height: 2).offset(x: size * 0.22)
                .rotationEffect(.degrees(135 + 270 * t))
        }
        .frame(width: size, height: size)
        .shadow(color: .black.opacity(0.6), radius: 3, y: 2)
        .contentShape(Circle())
        .gesture(DragGesture(minimumDistance: 1)
            .onChanged { g in
                if start == nil { start = value }
                let span = range.upperBound - range.lowerBound
                value = min(max((start ?? value) - g.translation.height / 150 * span, range.lowerBound), range.upperBound)
            }
            .onEnded { _ in start = nil })
        .simultaneousGesture(TapGesture(count: 2).onEnded { value = defaultValue })
    }
}

// MARK: - Szintmérők

/// Vízszintes L/R szintmérő zöld→sárga→piros sávval és dB skálával
struct StudioLRMeter: View {
    @ObservedObject var live: LiveData

    var body: some View {
        VStack(spacing: 4) {
            VStack(spacing: 5) {
                row("L", live.left)
                row("R", live.right)
            }
            .padding(.vertical, 7).padding(.horizontal, 9)
            .studioRecess(6)
            HStack(spacing: 0) {
                Color.clear.frame(width: 29, height: 16)
                GeometryReader { geo in
                    ForEach(Array(stride(from: -60, through: 0, by: 6)), id: \.self) { db in
                        let x = geo.size.width * CGFloat(Double(db + 60) / 60)
                        VStack(spacing: 1) {
                            Rectangle().fill(Studio.textSoft.opacity(0.6)).frame(width: 1, height: 4)
                            Text("\(db)").font(DS.mono(7.5)).foregroundStyle(Studio.textSoft)
                        }
                        .fixedSize()
                        .position(x: x, y: 9)
                    }
                }
                .frame(height: 16)
                Color.clear.frame(width: 9, height: 16)
            }
        }
    }

    private func row(_ name: String, _ peak: Float) -> some View {
        HStack(spacing: 10) {
            Text(name).font(DS.font(10, .bold)).foregroundStyle(Studio.textSoft).frame(width: 10)
            StudioBar(peak: peak, height: 6)
        }
    }
}

/// Egy vízszintes szintsáv (−60…0 dB)
struct StudioBar: View {
    let peak: Float
    var height: CGFloat = 4
    var body: some View {
        let db = 20 * log10(max(Double(peak), 1e-6))
        let t = min(max((db + 60) / 60, 0), 1)
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 1.5).fill(Color(hex: 0x0D0F13))
                LinearGradient(stops: [.init(color: Color(hex: 0x1FAE4E), location: 0), .init(color: Color(hex: 0x37D266), location: 0.72),
                                       .init(color: Color(hex: 0xD7C434), location: 0.86), .init(color: Color(hex: 0xE5413A), location: 1)],
                               startPoint: .leading, endPoint: .trailing)
                    .mask(alignment: .leading) { Rectangle().frame(width: max(geo.size.width * t, 0)) }
            }
        }
        .frame(height: height)
    }
}

// MARK: - Csúszka (sorokban)

struct StudioSlider: View {
    @Binding var value: Double
    var range: ClosedRange<Double> = 0...1
    var defaultValue: Double = 0
    var dimmed = false
    var tint: Color = Studio.green

    private var t: Double { (value - range.lowerBound) / (range.upperBound - range.lowerBound) }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, knob: CGFloat = 12
            let x = knob / 2 + CGFloat(min(max(t, 0), 1)) * (w - knob)
            ZStack(alignment: .leading) {
                Capsule().fill(Color(hex: 0x0D0F13)).frame(height: 3)
                    .overlay(Capsule().strokeBorder(.white.opacity(0.05), lineWidth: 0.5))
                Capsule().fill(dimmed ? Color(hex: 0x4A505B) : tint).frame(width: max(x, 0), height: 3)
                    .shadow(color: dimmed ? .clear : tint.opacity(0.6), radius: 3)
                Circle()
                    .fill(AngularGradient(colors: [Color(hex: 0xF2F3F5), Color(hex: 0x8A8E96), Color(hex: 0xE4E6EA), Color(hex: 0x767A82), Color(hex: 0xF2F3F5)], center: .center))
                    .frame(width: knob, height: knob)
                    .overlay(Circle().inset(by: 3.5).fill(Color(hex: 0x1A1C20)))
                    .shadow(color: .black.opacity(0.6), radius: 2, y: 1)
                    .offset(x: x - knob / 2)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { g in
                let p = min(max((g.location.x - knob / 2) / max(w - knob, 1), 0), 1)
                value = range.lowerBound + Double(p) * (range.upperBound - range.lowerBound)
            })
            .simultaneousGesture(TapGesture(count: 2).onEnded { value = defaultValue })
        }
        .frame(height: 16)
    }
}

// MARK: - Görgő (egér/trackpad) a nagy gombhoz

private struct ScrollWheelModifier: ViewModifier {
    let action: (CGFloat) -> Void
    @State private var monitor: Any?
    @State private var hovering = false

    func body(content: Content) -> some View {
        content
            .onHover { hovering = $0 }
            .onAppear {
                monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { e in
                    if hovering { action(e.scrollingDeltaY * (e.hasPreciseScrollingDeltas ? 1 : 8)); return nil }
                    return e
                }
            }
            .onDisappear { if let monitor { NSEvent.removeMonitor(monitor) } }
    }
}

extension View {
    func onScrollWheel(_ action: @escaping (CGFloat) -> Void) -> some View { modifier(ScrollWheelModifier(action: action)) }
}
