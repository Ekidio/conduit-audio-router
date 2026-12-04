import SwiftUI

// MARK: - Témák: Studio (alap), Crimson (fekete-piros), Aurora (üveges, kék-zöld fényekkel)

/// A felület témája (Settings → Appearance). A választás a "theme" kulcson mentődik; a gyökérnézetek
/// `.id(theme)`-mel újraépülnek, ezért a színek egyszerű statikus értékekként olvashatók (Studio.*, DS.*).
enum AppTheme: String, CaseIterable, Identifiable {
    case studio, silver, crimson, aurora

    var id: String { rawValue }
    static let storageKey = "theme"

    var title: String {
        switch self {
        case .studio: "Studio"
        case .silver: "Silver"
        case .crimson: "Crimson"
        case .aurora: "Aurora"
        }
    }

    var subtitle: String {
        switch self {
        case .studio: "Slate panels, chrome knob, green and blue light"
        case .silver: "Light gray panels, chrome knob, crisp blue and green"
        case .crimson: "Deep black, glowing red, dark metal knob"
        case .aurora: "Glass panels over a northern-lights glow"
        }
    }

    nonisolated(unsafe) private(set) static var current: AppTheme =
        AppTheme(rawValue: UserDefaults.standard.string(forKey: storageKey) ?? "") ?? .studio

    /// A mentett érték átvétele (ha máshonnan változott, pl. másik ablakból)
    static func sync(_ raw: String) {
        if raw != current.rawValue, let t = AppTheme(rawValue: raw) { current = t }
    }

    /// Téma váltása: előbb a gyorsítótár, aztán a mentés (erre épülnek újra a nézetek)
    static func apply(_ t: AppTheme) {
        current = t
        UserDefaults.standard.set(t.rawValue, forKey: storageKey)
    }

    var palette: ThemePalette {
        switch self {
        case .studio: .studio
        case .silver: .silver
        case .crimson: .crimson
        case .aurora: .aurora
        }
    }
}

/// Egy téma minden színe és stílusjegye
struct ThemePalette {
    enum Backdrop { case plain, crimson, aurora }

    /// világos téma (a rendszervezérlők, menük és szövegmezők világos megjelenéssel)
    var isLight = false
    // ablak, panelek
    var window: Color
    var windowTop: Color
    var backdrop: Backdrop
    var panelTop: Color
    var panelBottom: Color
    var panelOpacity: Double = 1
    var panelBorder: Color? = nil
    var recess: Color
    var edge: Color
    var headerTop: Color
    var headerBottom: Color
    // szöveg és fények (a szerepek: green = érték / be, blue = szint / kiemelés)
    var text: Color
    var textSoft: Color
    var green: Color
    var blue: Color
    var red: Color
    var amber: Color
    var title: Color
    var titleUppercase = false
    var appColors: [Color]
    // gombok
    var buttonTop: Color
    var buttonBottom: Color
    var pillTop: Color
    var pillBottom: Color
    var ledOff: Color
    var powerFace: [Color]
    var powerOff: Color
    // forgatógombok
    var knobRing: [Color]
    var knobCap: [Color]
    var pointer: Color
    var knobGlow: Color? = nil
    // szintmérők
    var track: Color
    var trackDim: Color
    var meter: [Gradient.Stop]
    var segmentedMeter = false
    var spectrum = false
    // menüsoros panel
    var menuDark = false
    var menuBg: Color
    var tileLight: Color
    var tileDark: Color
    var pill: Color
    var pillFill: Color
    var pillSelected: Color
    var menuTrack: Color
    var ink: Color
    var accent: Color
    var tileBorder: Color? = nil

    static let studio = ThemePalette(
        window: Color(hex: 0x15181E), windowTop: Color(hex: 0x1C2028), backdrop: .plain,
        panelTop: Color(hex: 0x2F3440), panelBottom: Color(hex: 0x242832),
        recess: Color(hex: 0x1B1E25), edge: Color(hex: 0x0C0E12),
        headerTop: Color(hex: 0x262A33), headerBottom: Color(hex: 0x1D2028),
        text: Color(hex: 0xD3D7DF), textSoft: Color(hex: 0x8C93A0),
        green: Color(hex: 0x23C25A), blue: Color(hex: 0x4AAEFF), red: Color(hex: 0xE5413A), amber: Color(hex: 0xE7B23C),
        title: Color(hex: 0x4AAEFF),
        appColors: [0x4AAEFF, 0xE7B23C, 0xE45FA8, 0x9B7BFF, 0x2FD1C5, 0xFF8A3D, 0xB5E04A, 0xFF5D5D].map { Color(hex: $0) },
        buttonTop: Color(hex: 0x30343C), buttonBottom: Color(hex: 0x202329),
        pillTop: Color(hex: 0x262A32), pillBottom: Color(hex: 0x1A1D23), ledOff: Color(hex: 0x111317),
        powerFace: [Color(hex: 0x273548), Color(hex: 0x10151C)], powerOff: Color(hex: 0x3A404B),
        knobRing: [0xF4F5F7, 0x8D9199, 0xE6E8EC, 0x6E727A, 0xF4F5F7, 0x9A9EA6, 0xF4F5F7].map { Color(hex: $0) },
        knobCap: [Color(hex: 0x2C2F35), Color(hex: 0x121316)], pointer: Color(hex: 0xC9CDD4),
        track: Color(hex: 0x0D0F13), trackDim: Color(hex: 0x4A505B),
        meter: [.init(color: Color(hex: 0x1FAE4E), location: 0), .init(color: Color(hex: 0x37D266), location: 0.72),
                .init(color: Color(hex: 0xD7C434), location: 0.86), .init(color: Color(hex: 0xE5413A), location: 1)],
        menuBg: Color(hex: 0x6E7179), tileLight: Color(hex: 0xA3A6AD), tileDark: Color(hex: 0x484B52),
        pill: Color(hex: 0xDDDFE3), pillFill: Color(hex: 0xC3C6CB), pillSelected: Color(hex: 0x45484F),
        menuTrack: Color(hex: 0x878A92), ink: Color(hex: 0x26282D), accent: Color(hex: 0xC8622E))

    static let silver = ThemePalette(
        isLight: true,
        window: Color(hex: 0xD3D6DB), windowTop: Color(hex: 0xE4E6EA), backdrop: .plain,
        panelTop: Color(hex: 0xF3F4F6), panelBottom: Color(hex: 0xE4E6EA),
        panelBorder: Color(hex: 0xFFFFFF),
        recess: Color(hex: 0xD2D5DB), edge: Color(hex: 0xA7ACB5),
        headerTop: Color(hex: 0xF0F1F4), headerBottom: Color(hex: 0xDFE2E6),
        text: Color(hex: 0x24272D), textSoft: Color(hex: 0x6A707B),
        green: Color(hex: 0x15A049), blue: Color(hex: 0x1C7ED6), red: Color(hex: 0xD8362F), amber: Color(hex: 0xC6870E),
        title: Color(hex: 0x1C7ED6),
        appColors: [0x1C7ED6, 0xD98E0B, 0xCF4590, 0x7656DE, 0x0EA597, 0xE2602A, 0x5E9E18, 0xD64545].map { Color(hex: $0) },
        buttonTop: Color(hex: 0xFAFBFC), buttonBottom: Color(hex: 0xE0E3E7),
        pillTop: Color(hex: 0xF8F9FA), pillBottom: Color(hex: 0xE3E6EA), ledOff: Color(hex: 0xBFC4CB),
        powerFace: [Color(hex: 0xF6F7F9), Color(hex: 0xD6DAE0)], powerOff: Color(hex: 0x9EA4AD),
        knobRing: [0xFFFFFF, 0x9DA1A9, 0xF0F1F3, 0x7E828A, 0xFFFFFF, 0xA9ADB5, 0xFFFFFF].map { Color(hex: $0) },
        knobCap: [Color(hex: 0x3A3D44), Color(hex: 0x16181C)], pointer: Color(hex: 0xE6E8EC),
        track: Color(hex: 0xBFC3CA), trackDim: Color(hex: 0xAFB4BC),
        meter: [.init(color: Color(hex: 0x15A049), location: 0), .init(color: Color(hex: 0x2CC060), location: 0.72),
                .init(color: Color(hex: 0xD4B21E), location: 0.86), .init(color: Color(hex: 0xD8362F), location: 1)],
        menuBg: Color(hex: 0xCDD0D5), tileLight: Color(hex: 0xEDEEF1), tileDark: Color(hex: 0x4A4D54),
        pill: Color(hex: 0xFFFFFF), pillFill: Color(hex: 0xD9DCE0), pillSelected: Color(hex: 0x3F4249),
        menuTrack: Color(hex: 0xA9ADB5), ink: Color(hex: 0x24272D), accent: Color(hex: 0x1C7ED6),
        tileBorder: Color(hex: 0xFFFFFF))

    static let crimson = ThemePalette(
        window: Color(hex: 0x080809), windowTop: Color(hex: 0x111113), backdrop: .crimson,
        panelTop: Color(hex: 0x18181A), panelBottom: Color(hex: 0x0F0F11),
        panelBorder: Color(hex: 0x2A2A2E),
        recess: Color(hex: 0x0A0A0B), edge: Color(hex: 0x000000),
        headerTop: Color(hex: 0x161618), headerBottom: Color(hex: 0x0D0D0F),
        text: Color(hex: 0xEDE7E7), textSoft: Color(hex: 0x8F8889),
        green: Color(hex: 0xFF3B36), blue: Color(hex: 0xFF5A48), red: Color(hex: 0xFF2A2A), amber: Color(hex: 0xFF8A3D),
        title: Color(hex: 0xFF3A33), titleUppercase: true,
        appColors: [0xFF3B3B, 0xFF9A3C, 0xE0445E, 0xFFC15C, 0xC92A3A, 0xFF6B4A, 0xF0506E, 0xD9573B].map { Color(hex: $0) },
        buttonTop: Color(hex: 0x242427), buttonBottom: Color(hex: 0x141416),
        pillTop: Color(hex: 0x1D1D20), pillBottom: Color(hex: 0x111113), ledOff: Color(hex: 0x1A0E0E),
        powerFace: [Color(hex: 0x2A1212), Color(hex: 0x0E0808)], powerOff: Color(hex: 0x3A2A2A),
        knobRing: [0x4A4A50, 0x1A1A1D, 0x3C3C42, 0x111113, 0x4A4A50, 0x222225, 0x4A4A50].map { Color(hex: $0) },
        knobCap: [Color(hex: 0x2A2A2E), Color(hex: 0x09090A)], pointer: Color(hex: 0xFF4A40),
        knobGlow: Color(hex: 0xFF2A2A),
        track: Color(hex: 0x070707), trackDim: Color(hex: 0x3A2E2E),
        meter: [.init(color: Color(hex: 0x7A1414), location: 0), .init(color: Color(hex: 0xE5322D), location: 0.62),
                .init(color: Color(hex: 0xFF7A45), location: 0.86), .init(color: Color(hex: 0xFFC27A), location: 1)],
        menuDark: true,
        menuBg: Color(hex: 0x0E0E10), tileLight: Color(hex: 0x1A1A1D), tileDark: Color(hex: 0x141416),
        pill: Color(hex: 0x2A2A2E), pillFill: Color(hex: 0x3A3A3F), pillSelected: Color(hex: 0x050505),
        menuTrack: Color(hex: 0x2A2A2E), ink: Color(hex: 0xEDE7E7), accent: Color(hex: 0xE5322D),
        tileBorder: Color(hex: 0x2C2C30))

    static let aurora = ThemePalette(
        window: Color(hex: 0x061016), windowTop: Color(hex: 0x0B1D25), backdrop: .aurora,
        panelTop: Color(hex: 0x15303A), panelBottom: Color(hex: 0x0B1B22), panelOpacity: 0.62,
        panelBorder: Color(hex: 0x3A6470),
        recess: Color(hex: 0x06121A), edge: Color(hex: 0x03090D),
        headerTop: Color(hex: 0x10242D), headerBottom: Color(hex: 0x0A171E),
        text: Color(hex: 0xDDF0F4), textSoft: Color(hex: 0x86A4AE),
        green: Color(hex: 0x3DDC84), blue: Color(hex: 0x39B8FF), red: Color(hex: 0xFF5A5F), amber: Color(hex: 0xF5B342),
        title: Color(hex: 0x4FC8FF),
        appColors: [0x2FD1E5, 0xFF8A3D, 0x8BE04A, 0x39B8FF, 0xC77DFF, 0xFFC94A, 0xFF6FA8, 0x3DDC84].map { Color(hex: $0) },
        buttonTop: Color(hex: 0x1C3540), buttonBottom: Color(hex: 0x10222A),
        pillTop: Color(hex: 0x16303A), pillBottom: Color(hex: 0x0C1D24), ledOff: Color(hex: 0x0A161C),
        powerFace: [Color(hex: 0x16384A), Color(hex: 0x081820)], powerOff: Color(hex: 0x2A4550),
        knobRing: [0x3A5560, 0x13232B, 0x2E4752, 0x0C1820, 0x3A5560, 0x1A2E37, 0x3A5560].map { Color(hex: $0) },
        knobCap: [Color(hex: 0x1D2E36), Color(hex: 0x070F14)], pointer: Color(hex: 0x8FD8FF),
        knobGlow: Color(hex: 0x39B8FF),
        track: Color(hex: 0x041016), trackDim: Color(hex: 0x2A4550),
        meter: [.init(color: Color(hex: 0x1FCB6A), location: 0), .init(color: Color(hex: 0x6BE06A), location: 0.62),
                .init(color: Color(hex: 0xE8D33A), location: 0.84), .init(color: Color(hex: 0xFF5A5F), location: 1)],
        segmentedMeter: true, spectrum: true,
        menuDark: true,
        menuBg: Color(hex: 0x09171D), tileLight: Color(hex: 0x13262E), tileDark: Color(hex: 0x0E1E25),
        pill: Color(hex: 0x1B3640), pillFill: Color(hex: 0x264753), pillSelected: Color(hex: 0x081419),
        menuTrack: Color(hex: 0x1B3640), ink: Color(hex: 0xDDF0F4), accent: Color(hex: 0x2FD1E5),
        tileBorder: Color(hex: 0x2A4E5A))
}

/// Gyökérnézet-burkoló: témaváltáskor a teljes tartalom újraépül az új színekkel
struct Themed<Content: View>: View {
    @AppStorage(AppTheme.storageKey) private var theme = AppTheme.studio.rawValue
    @ViewBuilder var content: () -> Content
    var body: some View {
        let _ = AppTheme.sync(theme)
        content().id(theme)
    }
}

// MARK: - Ablakháttér a téma szerint

struct ThemeBackdrop: View {
    var body: some View {
        let p = AppTheme.current.palette
        ZStack {
            LinearGradient(colors: [p.windowTop, p.window], startPoint: .top, endPoint: .bottom)
            switch p.backdrop {
            case .plain:
                EmptyView()
            case .crimson:
                // mély fekete, halvány vörös izzás és sötét szélek
                RadialGradient(colors: [Color(hex: 0x5A0E0E).opacity(0.35), .clear], center: UnitPoint(x: 0.18, y: 0.35),
                               startRadius: 0, endRadius: 520)
                RadialGradient(colors: [.clear, .black.opacity(0.55)], center: .center, startRadius: 300, endRadius: 900)
            case .aurora:
                // északi fény: türkiz, kék és borostyán foltok
                RadialGradient(colors: [Color(hex: 0x0E7A78).opacity(0.55), .clear], center: UnitPoint(x: 0.12, y: 0.15),
                               startRadius: 0, endRadius: 520)
                RadialGradient(colors: [Color(hex: 0x1D4FA8).opacity(0.45), .clear], center: UnitPoint(x: 0.55, y: 1.05),
                               startRadius: 0, endRadius: 560)
                RadialGradient(colors: [Color(hex: 0xB4561E).opacity(0.38), .clear], center: UnitPoint(x: 1.0, y: 0.55),
                               startRadius: 0, endRadius: 460)
                RadialGradient(colors: [Color(hex: 0x2F9E6A).opacity(0.25), .clear], center: UnitPoint(x: 0.42, y: 0.0),
                               startRadius: 0, endRadius: 380)
            }
        }
        .ignoresSafeArea()
    }
}

// MARK: - Spektrum (Aurora): a master szintjére mozduló sávok a nagy gomb fölött

struct SpectrumBars: View {
    @ObservedObject var live: LiveData
    var bars = 32

    var body: some View {
        let level = Double(max(live.left, live.right))
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: level < 0.0005)) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            Canvas { ctx, size in
                let w = size.width / CGFloat(bars)
                let db = 20 * log10(max(level, 1e-6))
                let l = min(max((db + 54) / 54, 0), 1)
                for i in 0..<bars {
                    let x = Double(i) / Double(bars - 1)
                    // hangszínkép-szerű alak: erősebb mélyek és középtartomány, sávonként saját mozgással
                    let shape = 0.55 + 0.45 * sin(x * 5.2 + 0.6) * (1 - x * 0.5)
                    let wobble = 0.65 + 0.35 * sin(t * (3.1 + Double(i % 7) * 0.7) + Double(i) * 1.7)
                    let h = max(0.06, l * shape * wobble) * size.height
                    let rect = CGRect(x: CGFloat(i) * w + w * 0.18, y: size.height - h, width: w * 0.64, height: h)
                    let c = Color(hex: 0x2FD1C5).opacity(0.35 + 0.65 * (h / size.height))
                    ctx.fill(Path(roundedRect: rect, cornerRadius: 1), with: .color(c))
                }
            }
        }
        .shadow(color: Color(hex: 0x2FD1C5).opacity(0.5), radius: 4)
        .allowsHitTesting(false)
    }
}

// MARK: - Beállítások ablak

struct SettingsView: View {
    @AppStorage(AppTheme.storageKey) private var theme = AppTheme.studio.rawValue

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Appearance").font(DS.font(15, .bold))
            Text("Choose how Conduit looks. The menu bar panel follows the theme too.")
                .font(DS.font(11.5)).foregroundStyle(.secondary)
            LazyVGrid(columns: [GridItem(.fixed(180), spacing: 14), GridItem(.fixed(180), spacing: 14),
                                GridItem(.fixed(180), spacing: 14)], alignment: .leading, spacing: 16) {
                ForEach(AppTheme.allCases) { t in
                    ThemeCard(theme: t, selected: theme == t.rawValue) {
                        AppTheme.apply(t)
                        theme = t.rawValue
                    }
                }
            }
            Divider()
            Text("Startup").font(DS.font(15, .bold))
            LoginItemToggle().toggleStyle(.checkbox)
        }
        .padding(24)
        .frame(width: 640)
    }
}

/// Kis előnézet egy témáról: háttér, panel, cím, gomb-ív és app-színek
private struct ThemeCard: View {
    let theme: AppTheme
    let selected: Bool
    let action: () -> Void

    var body: some View {
        let p = theme.palette
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                ZStack {
                    LinearGradient(colors: [p.windowTop, p.window], startPoint: .top, endPoint: .bottom)
                    if theme == .aurora {
                        RadialGradient(colors: [Color(hex: 0x0E7A78).opacity(0.6), .clear], center: .topLeading, startRadius: 0, endRadius: 120)
                        RadialGradient(colors: [Color(hex: 0xB4561E).opacity(0.4), .clear], center: .trailing, startRadius: 0, endRadius: 90)
                    }
                    if theme == .crimson {
                        RadialGradient(colors: [Color(hex: 0x5A0E0E).opacity(0.5), .clear], center: .leading, startRadius: 0, endRadius: 120)
                    }
                    HStack(spacing: 8) {
                        RoundedRectangle(cornerRadius: 6)
                            .fill(LinearGradient(colors: [p.panelTop, p.panelBottom], startPoint: .top, endPoint: .bottom))
                            .opacity(p.panelOpacity == 1 ? 1 : 0.8)
                            .overlay {
                                ZStack {
                                    Circle().trim(from: 0, to: 0.75).stroke(p.green, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                                        .rotationEffect(.degrees(135)).frame(width: 46, height: 46)
                                        .shadow(color: p.green.opacity(0.8), radius: 3)
                                    Circle().trim(from: 0, to: 0.5).stroke(p.blue, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                                        .rotationEffect(.degrees(135)).frame(width: 34, height: 34)
                                    Circle().fill(AngularGradient(colors: p.knobRing, center: .center)).frame(width: 24, height: 24)
                                    Circle().fill(p.knobCap.last ?? .black).frame(width: 16, height: 16)
                                }
                            }
                            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(p.panelBorder ?? p.edge, lineWidth: 1))
                        VStack(alignment: .leading, spacing: 5) {
                            Text(p.titleUppercase ? "CONDUIT" : "Conduit").font(DS.font(12, .semibold))
                                .foregroundStyle(p.title).shadow(color: p.title.opacity(0.7), radius: 3)
                            ForEach(0..<3, id: \.self) { i in
                                RoundedRectangle(cornerRadius: 3).fill(p.recess)
                                    .overlay(alignment: .leading) {
                                        RoundedRectangle(cornerRadius: 1).fill(p.appColors[i]).frame(width: 2).padding(.vertical, 3).padding(.leading, 3)
                                    }
                                    .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(p.appColors[i].opacity(0.6), lineWidth: 0.8))
                                    .frame(height: 11)
                            }
                        }
                    }
                    .padding(10)
                }
                .frame(width: 180, height: 110)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(selected ? Color.accentColor : Color.primary.opacity(0.15), lineWidth: selected ? 2.5 : 1))
                HStack(spacing: 5) {
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(selected ? Color.accentColor : .secondary)
                    Text(theme.title).font(DS.font(12.5, .bold))
                }
                Text(theme.subtitle).font(DS.font(10.5)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(width: 180, alignment: .leading)
            }
        }
        .buttonStyle(.plain)
    }
}
