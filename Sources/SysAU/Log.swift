import Foundation
import os

private let logger = Logger(subsystem: "local.sysau.SysAU", category: "app")
private let logURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/SysAU.log")
private let logQueue = DispatchQueue(label: "sysau.log")

/// Naplózás a unified logba, stderr-re és a ~/Library/Logs/SysAU.log fájlba (Konzol.app-ban is megnyitható).
func dlog(_ message: String) {
    logger.notice("\(message, privacy: .public)")
    let line = "[SysAU] \(message)\n"
    FileHandle.standardError.write(Data(line.utf8))
    let stamp = ISO8601DateFormatter().string(from: .now)
    logQueue.async {
        let data = Data("\(stamp) \(line)".utf8)
        if let h = try? FileHandle(forWritingTo: logURL) {
            h.seekToEndOfFile(); h.write(data); try? h.close()
        } else {
            try? data.write(to: logURL)
        }
    }
}

/// Diagnosztika: a rendszerhang-felvételi (TCC AudioCapture) engedély állapota.
/// 0 = engedélyezve, 1 = tiltva, 2 = még nem döntött; nil = nem lekérdezhető.
func audioCapturePermissionStatus() -> Int? {
    guard let h = dlopen("/System/Library/PrivateFrameworks/TCC.framework/Versions/A/TCC", RTLD_NOW),
          let sym = dlsym(h, "TCCAccessPreflight") else { return nil }
    typealias Fn = @convention(c) (CFString, CFDictionary?) -> Int
    let fn = unsafeBitCast(sym, to: Fn.self)
    return fn("kTCCServiceAudioCapture" as CFString, nil)
}
