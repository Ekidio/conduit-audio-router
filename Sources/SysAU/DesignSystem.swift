import SwiftUI

/// Monokróm, hűvös szürke "widget" dizájn: lekerekített csempék, kapszula vezérlők, kerek ikongombok.
enum DS {
    // a menüsoros panel színei a témából (Theme.swift)
    private static var p: ThemePalette { AppTheme.current.palette }
    // háttér és csempék
    static var bg: Color { p.menuBg }
    static var tileLight: Color { p.tileLight }
    static var tileDark: Color { p.tileDark }

    // kapszulák, gombok
    static var pill: Color { p.pill }
    static var pillFill: Color { p.pillFill }
    static var knob: Color { p.pillSelected }
    static var track: Color { p.menuTrack }
    static let iconTile = Color(hex: 0x7A7D85)
    static let badge = Color(hex: 0x1C1D20)

    // szöveg
    static var ink: Color { p.ink }
    static var inkSoft: Color { p.ink.opacity(0.6) }
    static var inkFaint: Color { p.ink.opacity(0.38) }
    static let onDark = Color.white
    static let onDarkSoft = Color.white.opacity(0.72)

    // színek a szürke alapon
    static var accent: Color { p.accent }
    static let palette: [Color] = [0xC4513F, 0xC86A2C, 0xBF962E, 0x7F9A3A, 0x3F8F63, 0x2F8A88,
                                   0x3A78A8, 0x4F5FA8, 0x6E55A0, 0x9A4C8E, 0xB2546E, 0x9A7A55].map { Color(hex: $0) }
    static let green = Color(hex: 0x3F8F63)
    static let blue = Color(hex: 0x3A78A8)
    static let violet = Color(hex: 0x6E55A0)
    static let rose = Color(hex: 0xB2546E)
    static var red: Color { AppTheme.current == .studio ? Color(hex: 0xC4473F) : p.red }
    static var meter: LinearGradient {
        AppTheme.current == .studio
            ? LinearGradient(colors: [Color(hex: 0x3F8F63), Color(hex: 0xBF962E), Color(hex: 0xC4473F)], startPoint: .leading, endPoint: .trailing)
            : LinearGradient(stops: p.meter, startPoint: .leading, endPoint: .trailing)
    }

    static let radius: CGFloat = 26

    /// Feliratok: Plus Jakarta Sans (a DAWEKI rack betűje; az app Resources/Fonts mappájából)
    static func font(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        let name: String
        switch weight {
        case .heavy, .black: name = "PlusJakartaSans-ExtraBold"
        case .bold: name = "PlusJakartaSans-Bold"
        case .semibold: name = "PlusJakartaSans-SemiBold"
        default: name = "PlusJakartaSans-Medium"
        }
        return .custom(name, fixedSize: size)
    }

    /// Modul- és sávnevek: Bebas Neue
    static func display(_ size: CGFloat) -> Font { .custom("BebasNeue-Regular", fixedSize: size) }

    /// Kijelzők (LCD): JetBrains Mono
    static func mono(_ size: CGFloat, bold: Bool = false) -> Font {
        .custom(bold ? "JetBrainsMono-Bold" : "JetBrainsMono-Medium", fixedSize: size)
    }
}

// MARK: - Háttér

/// Egyszínű ablakháttér (a korábbi csíkozás nélkül)
struct StripedBackground: View {
    var body: some View {
        if !AppTheme.current.palette.menuDark { DS.bg.ignoresSafeArea() } else { ThemeBackdrop() }
    }
}

// MARK: - Csempe

struct Tile<Content: View>: View {
    enum Style { case light, dark }
    var style: Style = .light
    var padding: CGFloat = 18
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: DS.radius, style: .continuous)
                    .fill(style == .light ? DS.tileLight : DS.tileDark)
            )
            .overlay(RoundedRectangle(cornerRadius: DS.radius, style: .continuous)
                .strokeBorder((AppTheme.current.palette.tileBorder ?? .clear).opacity(0.8), lineWidth: 1))
            .foregroundStyle(style == .light ? DS.ink : DS.onDark)
    }
}

/// Csempe-címke (kis, nagybetűs, ritkított)
struct TileLabel: View {
    let text: String
    var dark = false
    var body: some View {
        Text(text.uppercased())
            .font(DS.font(11, .medium))
            .tracking(1.4)
            .foregroundStyle(dark ? DS.onDarkSoft : DS.inkSoft)
    }
}

// MARK: - Kapszula csúszka ("slide to unlock" stílus)

struct PillSlider: View {
    @Binding var value: Double
    var range: ClosedRange<Double> = 0...1
    var label: String? = nil
    var valueText: String? = nil
    var height: CGFloat = 46
    var centered = false
    var defaultValue: Double? = nil
    var knobIcon: String? = nil
    var tint: Color? = nil

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let k = height - 8
            let span = range.upperBound - range.lowerBound
            let t = CGFloat((value - range.lowerBound) / span)
            let knobX = 4 + t * (w - 8 - k)
            let centerX = 4 + 0.5 * (w - 8 - k) + k / 2
            ZStack(alignment: .leading) {
                Capsule().fill(DS.pill)
                if centered {
                    let a = min(centerX, knobX + k / 2), b = max(centerX, knobX + k / 2)
                    Capsule().fill(tint?.opacity(0.55) ?? DS.pillFill).frame(width: max(b - a, 0), height: k).offset(x: a)
                } else {
                    Capsule().fill(tint.map { AnyShapeStyle($0.opacity(0.75).gradient) } ?? AnyShapeStyle(DS.pillFill))
                        .frame(width: knobX + k + 4)
                }
                if centered {
                    HStack {
                        if let label { Text(label).foregroundStyle(DS.inkSoft) }
                        Spacer()
                        if let valueText { Text(valueText).monospacedDigit().foregroundStyle(DS.ink) }
                    }
                    .font(DS.font(13, .medium))
                    .padding(.horizontal, 18)
                } else {
                    // a szöveg mindig a gomb túloldalán, a szabad részen ül
                    let knobRight = t > 0.5
                    HStack(spacing: 8) {
                        if let label { Text(label).foregroundStyle(DS.inkSoft) }
                        if let valueText { Text(valueText).monospacedDigit().foregroundStyle(DS.ink) }
                    }
                    .font(DS.font(13, .medium))
                    .lineLimit(1)
                    .frame(width: max(knobRight ? knobX - 12 : w - (knobX + k) - 12, 0),
                           alignment: knobRight ? .leading : .trailing)
                    .offset(x: knobRight ? 12 : knobX + k)
                }
                Circle()
                    .fill(DS.knob)
                    .overlay {
                        if let knobIcon {
                            Image(systemName: knobIcon).font(.system(size: k * 0.38, weight: .semibold)).foregroundStyle(.white)
                        }
                    }
                    .frame(width: k, height: k)
                    .shadow(color: .black.opacity(0.18), radius: 3, y: 1)
                    .offset(x: knobX)
            }
            .contentShape(Capsule())
            .gesture(DragGesture(minimumDistance: 0).onChanged { g in
                let nt = min(max((g.location.x - 4 - k / 2) / (w - 8 - k), 0), 1)
                var v = range.lowerBound + Double(nt) * span
                if centered, abs(v - (range.lowerBound + span / 2)) < span * 0.03 { v = range.lowerBound + span / 2 }
                value = v
            })
            .simultaneousGesture(TapGesture(count: 2).onEnded {
                if let d = defaultValue { withAnimation(.spring) { value = d } }
            })
        }
        .frame(height: height)
    }
}

// MARK: - Kapcsoló

struct PillToggle: View {
    @Binding var isOn: Bool
    var dark = false
    var tint: Color = DS.accent

    var body: some View {
        Button { withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) { isOn.toggle() } } label: {
            ZStack(alignment: isOn ? .trailing : .leading) {
                Capsule().fill(isOn ? tint : (dark ? Color.white.opacity(0.25) : DS.track))
                    .frame(width: 46, height: 26)
                Circle().fill(DS.pill).frame(width: 20, height: 20).padding(3)
                    .shadow(color: .black.opacity(0.15), radius: 1.5, y: 0.5)
            }
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Kerek gomb

struct CircleButton: View {
    let icon: String
    var size: CGFloat = 44
    var filled = true
    var active = false
    var help: String = ""
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: size * 0.38, weight: .semibold))
                .foregroundStyle(filled || active ? .white : DS.ink)
                .frame(width: size, height: size)
                .background(Circle().fill(active ? DS.red : (filled ? DS.knob : DS.pill)))
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

// MARK: - Kapszula gomb / menü-címke

struct PillLabel: View {
    let text: String
    var icon: String? = nil
    var selected = false
    var height: CGFloat = 34

    var body: some View {
        HStack(spacing: 6) {
            if let icon { Image(systemName: icon).font(.system(size: 12, weight: .semibold)) }
            Text(text).font(DS.font(13, .medium)).lineLimit(1)
        }
        .foregroundStyle(selected ? .white : DS.ink)
        .padding(.horizontal, 14)
        .frame(height: height)
        .background(Capsule().fill(selected ? DS.knob : DS.pill))
    }
}

// MARK: - Szintmérő (monokróm)

struct LevelMeter: View {
    @ObservedObject var live: LiveData
    var dark = false

    var body: some View {
        VStack(spacing: 4) {
            bar(live.left)
            bar(live.right)
        }
    }

    private func bar(_ peak: Float) -> some View {
        let db = 20 * log10(max(Double(peak), 1e-6))
        let t = min(max((db + 60) / 60, 0), 1)
        return GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(dark ? Color.white.opacity(0.18) : DS.track)
                DS.meter
                    .frame(width: geo.size.width)
                    .mask(alignment: .leading) { Capsule().frame(width: max(geo.size.width * t, 0)) }
                    .opacity(t > 0 ? 1 : 0)
            }
        }
        .frame(height: 4)
    }
}
