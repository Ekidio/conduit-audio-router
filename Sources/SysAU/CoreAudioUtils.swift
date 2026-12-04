import AppKit
import CoreAudio
import AudioToolbox

// MARK: - Hibák

struct CoreAudioError: LocalizedError {
    let status: OSStatus
    let what: String
    var errorDescription: String? { "\(what) failed (OSStatus \(status) \(fourCC(status)))" }
}

private func fourCC(_ s: OSStatus) -> String {
    let n = UInt32(bitPattern: s)
    let bytes = [24, 16, 8, 0].map { UInt8((n >> $0) & 0xFF) }
    guard bytes.allSatisfy({ $0 >= 32 && $0 < 127 }) else { return "" }
    return "'" + String(bytes: bytes, encoding: .ascii)! + "'"
}

@inline(__always)
func caCheck(_ status: OSStatus, _ what: @autoclosure () -> String) throws {
    if status != noErr { throw CoreAudioError(status: status, what: what()) }
}

// MARK: - Property helperek

enum CA {
    static let system = AudioObjectID(kAudioObjectSystemObject)

    static func address(_ selector: AudioObjectPropertySelector,
                        _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    static func get<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
                       scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
                       initial: T) throws -> T {
        var addr = address(selector, scope)
        var size = UInt32(MemoryLayout<T>.size)
        var value = initial
        let status = withUnsafeMutablePointer(to: &value) {
            AudioObjectGetPropertyData(object, &addr, 0, nil, &size, $0)
        }
        try caCheck(status, "Property read")
        return value
    }

    static func get<T, Q>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
                          qualifier: Q, initial: T) throws -> T {
        var addr = address(selector)
        var size = UInt32(MemoryLayout<T>.size)
        var value = initial
        var q = qualifier
        let status = withUnsafeMutablePointer(to: &value) { vp in
            withUnsafeMutablePointer(to: &q) { qp in
                AudioObjectGetPropertyData(object, &addr, UInt32(MemoryLayout<Q>.size), qp, &size, vp)
            }
        }
        try caCheck(status, "Property read")
        return value
    }

    static func set<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
                       scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal, value: T) throws {
        var addr = address(selector, scope)
        var v = value
        let status = withUnsafeMutablePointer(to: &v) {
            AudioObjectSetPropertyData(object, &addr, 0, nil, UInt32(MemoryLayout<T>.size), $0)
        }
        try caCheck(status, "Property write")
    }

    static func string(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
                       scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> String? {
        var addr = address(selector, scope)
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        var value: Unmanaged<CFString>? = nil
        let status = AudioObjectGetPropertyData(object, &addr, 0, nil, &size, &value)
        guard status == noErr, let v = value else { return nil }
        return v.takeRetainedValue() as String
    }

    static func array<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
                         scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> [T] {
        var addr = address(selector, scope)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(object, &addr, 0, nil, &size) == noErr, size > 0 else { return [] }
        let count = Int(size) / MemoryLayout<T>.stride
        return [T](unsafeUninitializedCapacity: count) { buf, initialized in
            let status = AudioObjectGetPropertyData(object, &addr, 0, nil, &size, buf.baseAddress!)
            initialized = status == noErr ? Int(size) / MemoryLayout<T>.stride : 0
        }
    }

    /// Egy kimeneti eszköz becsült kimeneti késése ezredmásodpercben
    /// (eszköz + stream késés + safety offset + buffer). Bluetoothnál ez a nagy tétel.
    static func outputLatencyMs(_ device: AudioObjectID) -> Double {
        let out = kAudioDevicePropertyScopeOutput
        let rate = (try? get(device, kAudioDevicePropertyNominalSampleRate, initial: Float64(0))) ?? 0
        guard rate > 0 else { return 0 }
        var frames = Double((try? get(device, kAudioDevicePropertyLatency, scope: out, initial: UInt32(0))) ?? 0)
        frames += Double((try? get(device, kAudioDevicePropertySafetyOffset, scope: out, initial: UInt32(0))) ?? 0)
        frames += Double((try? get(device, kAudioDevicePropertyBufferFrameSize, initial: UInt32(0))) ?? 0)
        let streams: [AudioStreamID] = array(device, kAudioDevicePropertyStreams, scope: out)
        if let st = streams.first {
            frames += Double((try? get(st, kAudioStreamPropertyLatency, initial: UInt32(0))) ?? 0)
        }
        return frames / rate * 1000
    }

    /// Kimeneti csatornák száma egy eszközön.
    static func outputChannelCount(_ device: AudioObjectID) -> Int {
        var addr = address(kAudioDevicePropertyStreamConfiguration, kAudioObjectPropertyScopeOutput)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(device, &addr, 0, nil, &size) == noErr, size > 0 else { return 0 }
        let raw = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { raw.deallocate() }
        guard AudioObjectGetPropertyData(device, &addr, 0, nil, &size, raw) == noErr else { return 0 }
        let abl = UnsafeMutableAudioBufferListPointer(raw.assumingMemoryBound(to: AudioBufferList.self))
        return abl.reduce(0) { $0 + Int($1.mNumberChannels) }
    }
}

// MARK: - Kimeneti eszközök

struct OutputDevice: Identifiable, Hashable {
    let id: AudioObjectID
    let uid: String
    let name: String
    let transport: UInt32

    /// Virtuális (loopback) eszköz, pl. BlackHole: amit ide küldünk, azt más appok felveszik –
    /// mellékkimenetként nem követi a fő hangerőt, és a hardveres hangerejéhez sem nyúlunk.
    var isLoopback: Bool { transport == kAudioDeviceTransportTypeVirtual }

    var symbol: String {
        switch transport {
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: return "headphones"
        case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort: return "tv"
        case kAudioDeviceTransportTypeAirPlay: return "airplayaudio"
        case kAudioDeviceTransportTypeUSB: return "cable.connector"
        case kAudioDeviceTransportTypeBuiltIn: return "laptopcomputer"
        default: return "hifispeaker"
        }
    }

    static func all() -> [OutputDevice] {
        let ids: [AudioObjectID] = CA.array(CA.system, kAudioHardwarePropertyDevices)
        return ids.compactMap { id in
            guard CA.outputChannelCount(id) > 0,
                  let uid = CA.string(id, kAudioDevicePropertyDeviceUID),
                  let name = CA.string(id, kAudioObjectPropertyName) else { return nil }
            let transport = (try? CA.get(id, kAudioDevicePropertyTransportType, initial: UInt32(0))) ?? 0
            // A saját (és más appok) aggregate eszközeit nem kínáljuk fel kimenetnek.
            if transport == kAudioDeviceTransportTypeAggregate { return nil }
            return OutputDevice(id: id, uid: uid, name: name, transport: transport)
        }
    }

    static func systemDefaultID() -> AudioObjectID {
        (try? CA.get(CA.system, kAudioHardwarePropertyDefaultOutputDevice, initial: AudioObjectID(kAudioObjectUnknown)))
            ?? AudioObjectID(kAudioObjectUnknown)
    }
}

// MARK: - Hangot adó processzek

struct AudioProcess: Identifiable, Hashable {
    let id: AudioObjectID
    let pid: pid_t
    let bundleID: String
    let name: String
    let isPlaying: Bool
    let icon: NSImage?

    static func == (a: AudioProcess, b: AudioProcess) -> Bool { a.id == b.id && a.isPlaying == b.isPlaying }
    func hash(into h: inout Hasher) { h.combine(id) }

    static func all() -> [AudioProcess] {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let ids: [AudioObjectID] = CA.array(CA.system, kAudioHardwarePropertyProcessObjectList)
        let list: [AudioProcess] = ids.compactMap { id in
            guard let pid = try? CA.get(id, kAudioProcessPropertyPID, initial: pid_t(0)), pid != ownPID else { return nil }
            let bundleID = CA.string(id, kAudioProcessPropertyBundleID) ?? ""
            let running = (try? CA.get(id, kAudioProcessPropertyIsRunningOutput, initial: UInt32(0))) ?? 0
            let app = NSRunningApplication(processIdentifier: pid)
            let name = app?.localizedName ?? (bundleID.isEmpty ? "PID \(pid)" : bundleID)
            if bundleID.isEmpty && app == nil { return nil }
            return AudioProcess(id: id, pid: pid, bundleID: bundleID, name: name,
                                isPlaying: running != 0, icon: app?.icon)
        }
        return list.sorted {
            if $0.isPlaying != $1.isPlaying { return $0.isPlaying }
            return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    /// A saját processz Core Audio objektuma (hogy kizárhassuk a tapből és ne legyen visszacsatolás).
    static func ownObjectID() -> AudioObjectID? {
        let id = try? CA.get(CA.system, kAudioHardwarePropertyTranslatePIDToProcessObject,
                             qualifier: ProcessInfo.processInfo.processIdentifier,
                             initial: AudioObjectID(kAudioObjectUnknown))
        guard let id, id != kAudioObjectUnknown else { return nil }
        return id
    }
}
