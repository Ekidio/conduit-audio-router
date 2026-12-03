import SwiftUI

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255, opacity: opacity)
    }
}

enum Fmt {
    static func freq(_ f: Float) -> String {
        if f >= 1000 {
            let k = f / 1000
            return (k >= 10 || k == k.rounded() ? String(format: "%.0f", k) : String(format: "%.1f", k)) + " kHz"
        }
        return String(format: "%.0f Hz", f)
    }
    static func db(_ g: Float) -> String { let v = abs(g) < 0.05 ? 0 : g; return String(format: "%+.1f dB", v) }
    static func pct(_ v: Double) -> String { "\(Int((v * 100).rounded()))%" }
}

/// Fejlesztői snapshot mód (ImageRenderer nem rajzol ScrollView-t)
enum Snapshot { nonisolated(unsafe) static var active = false }

