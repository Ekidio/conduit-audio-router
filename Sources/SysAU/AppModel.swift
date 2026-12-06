import Combine
import AVFoundation
import CoreAudio
import SwiftUI

// MARK: - Mentett adatok

struct ChainItem: Codable, Equatable {
    var type: UInt32
    var subtype: UInt32
    var manufacturer: UInt32
    var name: String
    var maker: String
    var bypassed: Bool
    var state: Data?
}

/// Egy mixersáv mentett állapota.
struct StripConfig: Codable, Equatable {
    /// régi formátum: egyetlen kimenet (csak olvasáshoz)
    var output: String?
    /// a sáv kimeneti eszközei (UID-k); üres/nil = minden aktív kimenet
    var outputs: [String]?
    var outputList: [String] { outputs ?? output.map { [$0] } ?? [] }
    var inserts: [ChainItem] = []
    var fader: Float = MixerStrip.unityFader
    var pan: Float = 0
    var muted = false
    var solo = false

    init() {}

    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        output = try c.decodeIfPresent(String.self, forKey: .output)
        outputs = try c.decodeIfPresent([String].self, forKey: .outputs)
        inserts = try c.decodeIfPresent([ChainItem].self, forKey: .inserts) ?? []
        fader = try c.decodeIfPresent(Float.self, forKey: .fader) ?? MixerStrip.unityFader
        pan = try c.decodeIfPresent(Float.self, forKey: .pan) ?? 0
        muted = try c.decodeIfPresent(Bool.self, forKey: .muted) ?? false
        solo = try c.decodeIfPresent(Bool.self, forKey: .solo) ?? false
    }

}

/// Egy kimeneti eszköz beállítása a többkimenetes lejátszáshoz.
struct OutputTrim: Codable, Equatable {
    /// késleltetés ezredmásodpercben (a gyorsabb eszközt késleltetjük a lassabbhoz, pl. Bluetooth-hoz)
    var delayMs: Double = 0
    /// szint 0…1 (szorzó)
    var level: Double = 1
    /// az Auto Sync által mért relatív késés (ms, a leggyorsabbhoz képest) – a térkép animációjához
    var measuredMs: Double?
}

/// Mixer-preset: az összes sáv (effektek a plugin-állapotokkal, fader, pan, M/S).
/// A régi formátum (`chain`: egyetlen lánc) betöltéskor a Master sávra kerül.
struct SoundPreset: Codable, Identifiable, Equatable {
    var id: String { name }
    var name: String
    var chain: [ChainItem] = []
    var strips: [String: StripConfig]?
}

/// App-keverő bejegyzés: egy alkalmazás (a segédfolyamataival együtt).
struct MixerApp: Identifiable, Equatable {
    var id: String { key }
    let key: String
    let name: String
    let icon: NSImage?
    let processIDs: [AudioObjectID]
    let isPlaying: Bool

    static func == (a: MixerApp, b: MixerApp) -> Bool {
        a.key == b.key && a.processIDs == b.processIDs && a.isPlaying == b.isPlaying
    }
}

/// Gyorsan (30 Hz) frissülő adatok külön objektumban, hogy ne rajzoljon újra mindent.
final class LiveData: ObservableObject {
    @Published var left: Float = 0
    @Published var right: Float = 0
    /// Sávszintek (sáv kulcs → csúcs), fader után
    @Published var stripLevels: [String: Float] = [:]
    /// Kimenetenkénti szintek (eszköz UID → csúcs)
    @Published var outputLevels: [String: Float] = [:]
}

// MARK: - Mixersáv

@MainActor
final class MixerStrip: ObservableObject, Identifiable {
    static let systemKey = "system"
    static let masterKey = "master"
    /// Fader-pozíció 0…1; erősítés = pos² · 2 (0,7071 = 0 dB, teteje +6 dB)
    nonisolated static let unityFader: Float = 0.70710677

    nonisolated static func gain(_ pos: Float) -> Float { pos * pos * 2 }
    nonisolated static func position(forDB db: Float) -> Float { sqrt(pow(10, db / 20) / 2) }

    nonisolated let key: String
    nonisolated var id: String { key }
    @Published var name: String
    @Published var icon: NSImage?
    /// kimeneti eszközök (UID-k); üres = minden aktív kimenet
    @Published var outputs: [String]
    @Published var inserts: [EffectSlot] = []
    @Published var fader: Float
    @Published var pan: Float
    @Published var muted: Bool
    @Published var solo: Bool
    let faderNode = AVAudioMixerNode()
    /// további faderek, ha az app több kimeneti engine-be is szól (egy node csak egy engine-é lehet)
    private var extraFaders: [String: AVAudioMixerNode] = [:]
    func fader(for uid: String, primary: Bool) -> AVAudioMixerNode {
        if primary { return faderNode }
        if let f = extraFaders[uid] { return f }
        let f = AVAudioMixerNode(); extraFaders[uid] = f; return f
    }
    var allFaders: [AVAudioMixerNode] { [faderNode] + extraFaders.values }
    var isMaster: Bool { key == Self.masterKey }
    /// Egy kimeneti eszköz AU lánca (kulcs: "out:<UID>")
    var isOutput: Bool { key.hasPrefix(Self.outputPrefix) }
    /// Van-e AU lánca (a master és a kimenetek; az appoknak nincs)
    var hasChain: Bool { isMaster || isOutput }
    nonisolated static let outputPrefix = "out:"
    /// „No output”: az app egyik kimenetre sem szól (a kimenetlistában ez az egyetlen elem)
    nonisolated static let noOutput = "none"
    var isNoOutput: Bool { outputs == [Self.noOutput] }
    var isSystem: Bool { key == Self.systemKey }

    init(key: String, name: String, icon: NSImage?, config: StripConfig) {
        self.key = key
        self.name = name
        self.icon = icon
        outputs = config.outputList
        fader = config.fader
        pan = config.pan
        muted = config.muted
        solo = config.solo
    }

    /// Jelút: a sáv AU effektjei sorban
    var slots: [EffectSlot] { inserts }
    var nodes: [AVAudioNode] { inserts.map(\.unit) }


    var dbText: String {
        let g = Self.gain(fader)
        guard g > 0.0001 else { return "-∞" }
        let db = 20 * log10(g)
        return String(format: "%.1f", abs(db) < 0.05 ? 0 : db)
    }
}

// MARK: - Modell

@MainActor
final class AppModel: ObservableObject {

    // Állapot
    @Published var isOn = false {
        didSet {
            guard isOn != oldValue else { return }
            if isOn { bootPending = true } else { bootWaiting = false }
            isOn ? start() : stop()
            saveSettings()
        }
    }
    /// Bekapcsoláskor egyszer lefut a „rack” animáció (nem minden újraindításkor)
    private var bootPending = false
    private var bootWaiting = false
    @Published private(set) var bootDate: Date?
    @Published private(set) var isRunning = false
    @Published var errorMessage: String? { didSet { if let e = errorMessage { dlog("HIBA: \(e)") } } }

    // Kimenet és master hangerő (bal oldali panel = Master sáv fader/pan)
    @Published private(set) var devices: [OutputDevice] = []
    /// A fő kimenet (óra); nil = a rendszer alapértelmezett kimenete
    @Published var outputUID: String? { didSet { if outputUID != oldValue { scheduleRestart(after: 0.05); saveSettings() } } }
    /// További kimenetek, amelyek egyszerre szólnak a fővel (UID-k)
    @Published var extraOutputs: [String] = [] { didSet { if extraOutputs != oldValue { scheduleRestart(after: 0.05); saveSettings() } } }
    /// Kimenetenkénti késleltetés és szint (UID → beállítás)
    @Published private(set) var trims: [String: OutputTrim] = [:]
    /// A futó aggregate kimenetei, sorban (0 = fő)
    @Published private(set) var runningOutputs: [OutputDevice] = []
    @Published var volume: Double = 0.8 { didSet { applyGain(); saveSettings() } }
    @Published var boost = false { didSet { applyGain(); saveSettings() } }
    @Published var balance: Double = 0 { didSet { applyGain(); saveSettings() } }

    // Mixer
    @Published private(set) var mixerApps: [MixerApp] = []
    /// A mixer sávjai balról jobbra: System Audio, majd az appok (a Master külön)
    @Published private(set) var strips: [MixerStrip] = []
    let master: MixerStrip
    private var store: [String: MixerStrip] = [:]
    private var configs: [String: StripConfig] = [:]
    private var tappedKeys: [String] = []          // a tapek sorrendje (1…)
    private var tappedProcessIDs: [[AudioObjectID]] = []
    private var seenApps: Set<String> = []

    // Presetek
    @Published private(set) var presets: [SoundPreset] = []
    @Published var activePresetName: String?

    // Effektek
    @Published private(set) var components: [EffectComponent] = []
    @Published private(set) var loadingEffect = false

    let live = LiveData()

    private let core = RenderCore()
    private lazy var effects = MixEngines(core: core)
    private let tap = SystemAudioTap()
    private var liveTimer: Timer?
    private var processTimer: Timer?
    private var volumeTimer: Timer?
    private var healthTimer: Timer?
    private var listeners: [(AudioObjectPropertySelector, AudioObjectPropertyListenerBlock)] = []
    private var slotObservers: [UUID: AnyCancellable] = [:]
    private var restoring = true
    private var pendingRestart: DispatchWorkItem?
    private var pendingSave: DispatchWorkItem?

    init() {
        master = MixerStrip(key: MixerStrip.masterKey, name: "Master", icon: nil, config: StripConfig())
        loadSettings()
        store[MixerStrip.masterKey] = master
        refreshDevices()
        components = EffectComponent.installed()
        installListeners()
        installPowerObservers()
        applyGain()
        syncStrips()
        refreshProcesses()
        dlog("init: \(devices.count) kimenet, appok: \(mixerApps.map(\.key)), \(components.count) AU effekt")
        processTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refreshProcesses() }
        }
        healthTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.checkHealth() }
        }
        readSystemVolume()
        volumeTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.readSystemVolume()
            }
        }
        Task {
            await loadUnits(master)
            for s in store.values where s.isOutput { await loadUnits(s) }
            restoring = false
            if UserDefaults.standard.bool(forKey: "isOn") { isOn = true }
            if ProcessInfo.processInfo.environment["SYSAU_OPEN_PLUGINS"] != nil {
                for s in [master] + strips { s.slots.forEach(openUI) }
            }
        }
    }

    // MARK: - Indítás / leállítás

    private func resolvedOutput() -> OutputDevice? {
        if let uid = outputUID, let d = devices.first(where: { $0.uid == uid }) { return d }
        let def = OutputDevice.systemDefaultID()
        return devices.first(where: { $0.id == def }) ?? devices.first
    }

    var currentOutput: OutputDevice? { resolvedOutput() }
    var sampleRate: Double { tap.sampleRate }

    /// Saját tapet kap minden app, aminek sávja van (a többi a System Audio sávba megy).
    private func tapGroups() -> [MixerApp] {
        Array(mixerApps.filter { !$0.processIDs.isEmpty }.prefix(RenderCore.maxTaps - 1))
    }

    /// Az aktív kimenetek: a fő, majd a bekapcsolt további eszközök (ami épp elérhető).
    var activeOutputs: [OutputDevice] {
        guard let main = resolvedOutput() else { return [] }
        var list = [main]
        for uid in extraOutputs where uid != main.uid {
            if let d = devices.first(where: { $0.uid == uid }) { list.append(d) }
        }
        return Array(list.prefix(RenderCore.maxOutputs))
    }

    /// Melyik sáv hová szól: a „minden kimenet” appok a fő keverékbe, a többi a saját kimenetébe;
    /// minden kimenetnek saját AU lánca lehet.
    private func graphPlan() -> (main: [StripGraph], outputs: [OutputPlan]) {
        var main: [StripGraph] = []
        var outs = runningOutputs.map { OutputPlan(strips: [], fx: outputStrip($0.uid)?.nodes ?? []) }
        func add(_ s: MixerStrip, tap: Int) {
            let targets = s.outputs.compactMap { uid in runningOutputs.firstIndex { $0.uid == uid } }
            if s.outputs.isEmpty {
                main.append(StripGraph(tap: tap, units: [], fader: s.faderNode))
            } else {
                // csak a bekötött, bekapcsolt eszközökön szól; ha egyik sincs bekapcsolva, sehol
                // (nem kerül át automatikusan máshová)
                for (k, d) in targets.enumerated() {
                    outs[d].strips.append(StripGraph(tap: tap, units: [],
                                                     fader: s.fader(for: runningOutputs[d].uid, primary: k == 0)))
                }
            }
        }
        if let sys = store[MixerStrip.systemKey] { add(sys, tap: 0) }
        for (i, key) in tappedKeys.enumerated() {
            if let s = store[key] { add(s, tap: i + 1) }
        }
        return (main, outs)
    }

    /// Egy kimeneti eszköz AU láncának „sávja”.
    func outputStrip(_ uid: String) -> MixerStrip? { store[MixerStrip.outputPrefix + uid] }

    private func rebuildEngines(_ sr: Double) throws {
        let plan = graphPlan()
        try effects.rebuild(sampleRate: sr, main: plan.main, master: master.nodes, outputs: plan.outputs)
    }

    private func start() {
        errorMessage = nil
        refreshDevices()
        refreshProcesses()
        let outs = activeOutputs
        guard let output = outs.first else {
            errorMessage = "No output device found."
            return
        }
        dlog("Hangfelvételi engedély (TCC): \(audioCapturePermissionStatus().map(String.init) ?? "?") (0 = engedélyezve)")
        let groups = tapGroups()
        tappedKeys = groups.map(\.key)
        tappedProcessIDs = groups.map(\.processIDs)
        do {
            runningOutputs = outs
            restoreDelayProfile()
            try tap.start(appGroups: tappedProcessIDs, outputs: outs, core: core) { sr in
                try rebuildEngines(sr)
            }
            applyMix()
            readSystemVolume()
            applyOutputTrims()
            syncOutputVolumes()
            // a Bluetooth eszköz a lejátszás indulásakor visszaállhat a saját mentett hangerejére → újra beállítjuk
            for t in [0.6, 1.5, 3.0] {
                DispatchQueue.main.asyncAfter(deadline: .now() + t) { [weak self] in
                    guard let self, self.isRunning else { return }
                    self.syncOutputVolumes()
                }
            }
            isRunning = true
            watchRunningDevices()
            ioWatch = IOWatch(callbacks: core.callbacks)
            if bootPending {
                bootPending = false
                if mainWindowVisible { runBootSweep() } else { bootWaiting = true }
            }
            dlog("Elindult: \(outs.map(\.name).joined(separator: " + ")) (fő: \(output.name)) @ \(Int(tap.sampleRate)) Hz, \(tap.tapIDs.count) tap, appsávok: \(tappedKeys)")
            startLive()
            for t in [1.0, 4.0] {
                DispatchQueue.main.asyncAfter(deadline: .now() + t) { [core] in
                    dlog("IO (\(Int(t)) s): \(core.callbacks) ciklus, \(core.lastInBuffers) bemeneti buffer, \(core.lastOutChannels) kimeneti csatorna, render: \(core.renderBlock != nil)")
                }
            }
        } catch {
            isRunning = false
            runningOutputs = []
            errorMessage = error.localizedDescription
        }
    }

    private func stop() {
        unwatchRunningDevices()
        tap.stop()
        effects.stop()
        isRunning = false
        runningOutputs = []
        stopLive()
    }

    private func restartIfRunning() {
        pendingRestart = nil
        guard isOn, !restoring else { return }
        stop()
        start()
    }

    private func scheduleRestart(after delay: Double = 0.25) {
        pendingRestart?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.restartIfRunning() }
        pendingRestart = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func rebuildGraph() {
        guard isRunning else { return }
        do {
            try rebuildEngines(sampleRate)
            applyMix()
        } catch {
            errorMessage = "Mixer error: \(error.localizedDescription)"
        }
    }

    func shutdown() {
        snapshotAll()
        saveMixerNow()
        stop()
    }

    // MARK: - Master hangerő

    var maxGain: Double { boost ? 2 : 1 }

    private func applyGain() {
        // ha a kimenetnek van rendszerhangereje, a fő hangerő az (F11/F12); a digitális erősítés csak a Boost
        let v = Float(systemVolumeAvailable ? maxGain : volume * volume * maxGain)
        let b = Float(balance)
        core.gainL = v * min(1, 1 - b)
        core.gainR = v * min(1, 1 + b)
        applyOutputTrims()
    }

    // MARK: - Több kimenet: be/ki, fő kimenet, késleltetés, szint

    func trim(_ uid: String) -> OutputTrim { trims[uid] ?? OutputTrim() }
    func isActive(_ d: OutputDevice) -> Bool { activeOutputs.contains { $0.uid == d.uid } }
    func isMain(_ d: OutputDevice) -> Bool { resolvedOutput()?.uid == d.uid }

    /// Egy további kimenet be/ki (a fő kimenet nem kapcsolható ki, csak lecserélhető).
    func toggleOutput(_ d: OutputDevice) {
        guard !isMain(d) else { return }
        recordUndo(extraOutputs.contains(d.uid) ? "Turn Off Output" : "Turn On Output")
        if extraOutputs.contains(d.uid) {
            extraOutputs.removeAll { $0 == d.uid }
        } else if activeOutputs.count < RenderCore.maxOutputs {
            extraOutputs.append(d.uid)
        }
    }

    /// Fő kimenet (óra) cseréje; az eddigi fő tovább szól további kimenetként.
    func makeMain(_ d: OutputDevice) {
        guard !isMain(d) else { return }
        recordUndo("Main Output")
        let previous = resolvedOutput()?.uid
        var extras = extraOutputs.filter { $0 != d.uid }
        if let previous, !extras.contains(previous) { extras.insert(previous, at: 0) }
        extraOutputs = extras
        outputUID = d.uid
    }

    func setDelay(_ uid: String, ms: Double) {
        trims[uid, default: OutputTrim()].delayMs = min(max(ms, 0), maxDelayMs)
        applyOutputTrims(); storeDelayProfile(); saveSettings()
    }

    // A késés relatív (melyik eszköz mihez képest), ezért kimenet-kombinációnként is megjegyezzük:
    // ha ugyanez a kombináció újra összeáll (pl. a BT újracsatlakozik), a hozzá tartozó késések jönnek vissza.
    private var delayProfiles: [String: [String: Double]] =
        UserDefaults.standard.dictionary(forKey: "delayProfiles") as? [String: [String: Double]] ?? [:]

    private var outputSetKey: String { runningOutputs.map(\.uid).sorted().joined(separator: "|") }

    private func storeDelayProfile() {
        guard runningOutputs.count > 1 else { return }
        delayProfiles[outputSetKey] = Dictionary(uniqueKeysWithValues: runningOutputs.map { ($0.uid, trim($0.uid).delayMs) })
        defaults.set(delayProfiles, forKey: "delayProfiles")
    }

    private func restoreDelayProfile() {
        guard runningOutputs.count > 1, let p = delayProfiles[outputSetKey] else { return }
        for (uid, ms) in p { trims[uid, default: OutputTrim()].delayMs = ms }
    }

    func setLevel(_ uid: String, _ v: Double) {
        trims[uid, default: OutputTrim()].level = min(max(v, 0), 1)
        applyOutputTrims(); saveSettings()
    }

    var maxDelayMs: Double { 1000 }

    /// Az eszköz becsült kimeneti késése (ms) – a Core Audio adatai alapján.
    func latencyMs(_ d: OutputDevice) -> Double { CA.outputLatencyMs(d.id) }

    // MARK: - Mért szinkron (mikrofon)

    @Published private(set) var syncing = false
    @Published var syncMessage: String?
    /// A szonár-animációhoz: mikor indult a mérés, mely kimenetek vettek részt, és mi lett az eredmény
    @Published private(set) var syncStart: Date?
    @Published private(set) var syncUIDs: [String] = []
    @Published private(set) var syncResult: (date: Date, ms: [String: Double])?
    @Published private(set) var syncFailed: Date?

    /// A hang „útjának” ideje egy kimenetig (ms): az eszköz késése (mért vagy becsült) + a beállított késleltetés
    func arrivalMs(_ d: OutputDevice) -> Double {
        let t = trim(d.uid)
        return (t.measuredMs ?? latencyMs(d)) + t.delayMs
    }

    /// Mért szinkron: minden aktív kimenet sorban egy rövid zajlöketet ad, a beépített mikrofon felveszi,
    /// a beérkezések különbségéből számoljuk a késleltetéseket (a gyorsabbakat a leglassabbhoz igazítva).
    func measureSync() {
        guard isRunning, runningOutputs.count > 1, !syncing else { return }
        syncing = true
        syncMessage = "Measuring… please keep quiet"
        syncStart = Date()
        syncUIDs = runningOutputs.map(\.uid)
        syncResult = nil
        syncFailed = nil
        Task {
            defer {
                syncing = false
                // a szonár még néhány másodpercig mutatja az eredményt
                DispatchQueue.main.asyncAfter(deadline: .now() + 4.2) { [weak self] in
                    guard let self, !self.syncing else { return }
                    self.syncStart = nil
                }
            }
            do {
                let lat = try await SyncMeasure.run(core: core, outputs: runningOutputs.count, sampleRate: sampleRate)
                let slowest = lat.max() ?? 0
                let fastest = lat.min() ?? 0
                for (d, dev) in runningOutputs.enumerated() {
                    trims[dev.uid, default: OutputTrim()].delayMs = ((slowest - lat[d]) * 10).rounded() / 10
                    trims[dev.uid, default: OutputTrim()].measuredMs = ((lat[d] - fastest) * 10).rounded() / 10
                }
                syncResult = (Date(), Dictionary(uniqueKeysWithValues: zip(runningOutputs.map(\.uid), lat.map { $0 - fastest })))
                applyOutputTrims(); storeDelayProfile(); saveSettings()
                let desc = zip(runningOutputs, lat).map { "\($0.name): \(Int(($1 - (lat.min() ?? 0)).rounded())) ms" }
                dlog("Mért szinkron: " + desc.joined(separator: ", "))
                syncMessage = "Done. Relative delay – " + desc.joined(separator: ", ")
            } catch {
                syncFailed = Date()
                syncMessage = error.localizedDescription
                dlog("Mért szinkron hiba: \(error.localizedDescription)")
            }
        }
    }

    /// A kimenetenkénti szint/késleltetés átadása a hangmotornak. A fő hangerő minden kimenet saját (hardveres)
    /// hangerejét állítja; csak a hangerő nélküli eszközökre hat digitálisan.
    private func applyOutputTrims() {
        let digital = Float(systemVolumeAvailable ? systemVolume * systemVolume : 1)
        let sr = isRunning ? sampleRate : 48_000
        for d in 0..<RenderCore.maxOutputs {
            guard d < runningOutputs.count else { core.outGain[d] = 1; core.outDelay[d] = 0; continue }
            let t = trim(runningOutputs[d].uid)
            let hw = d == 0 || hardwareVolume(runningOutputs[d].id) != nil
            // loopback (pl. BlackHole) mellékkimenet: felvételi cél, nem követi a fő hangerőt
            let fixed = d > 0 && runningOutputs[d].isLoopback
            core.outGain[d] = Float(t.level) * (hw || fixed ? 1 : digital)
            core.outDelay[d] = Int(t.delayMs / 1000 * sr)
        }
    }

    /// Fő hangerő 0…1: a macOS rendszerhangerő, vagy ha a kimenet nem tud hangerőt (pl. BlackHole), digitális.
    var mainVolume: Double { systemVolumeAvailable ? systemVolume : volume }

    func setMainVolume(_ v: Double) {
        if systemVolumeAvailable { setSystemVolume(v) } else { volume = min(max(v, 0), 1) }
    }

    var mainVolumeText: String { Fmt.pct(mainVolume * maxGain) }

    var masterDBText: String {
        let g = volume * volume * maxGain
        guard g > 0.0001 else { return "-∞" }
        return String(format: "%.1f", 20 * log10(g))
    }

    // MARK: - Sávok: fader, pan, mute, solo

    func setFader(_ s: MixerStrip, _ pos: Float) {
        let v = min(max(pos, 0), 1)
        guard v != s.fader else { return }
        recordUndo("Volume", coalesce: "fader:" + s.key)
        s.fader = v; mixChanged(s)
    }
    func toggleMute(_ s: MixerStrip) {
        recordUndo(s.muted ? "Unmute" : "Mute")
        s.muted.toggle(); mixChanged(s)
    }

    /// Az app kimenete: nil = minden aktív kimenet; egy eszköz = csak oda szól.
    func setOutput(_ s: MixerStrip, uid: String?) { setOutputs(s, uid.map { [$0] } ?? []) }

    /// „All Outputs”: bekötés minden ismert eszközre (az elérhetőkre és az emlékezetben lévőkre is)
    func setAllOutputs(_ s: MixerStrip) { setOutputs(s, knownOutputUIDs) }
    /// „All Live Outputs”: bekötés csak a most aktív (szóló) kimenetekre
    func setAllLiveOutputs(_ s: MixerStrip) { setOutputs(s, activeOutputs.map(\.uid)) }
    func isAllOutputs(_ s: MixerStrip) -> Bool {
        s.outputs.isEmpty || (!knownDevices.isEmpty && Set(s.outputs).isSuperset(of: knownOutputUIDs))
    }
    func isAllLiveOutputs(_ s: MixerStrip) -> Bool {
        !s.outputs.isEmpty && !activeOutputs.isEmpty && Set(s.outputs) == Set(activeOutputs.map(\.uid))
    }

    /// Egy kimenet hozzáadása/elvétele az app kimenetei közül (üres lista = mindenhol).
    func toggleAppOutput(_ s: MixerStrip, uid: String) {
        var list = s.outputs.filter { $0 != MixerStrip.noOutput }
        if let i = list.firstIndex(of: uid) { list.remove(at: i) } else { list.append(uid) }
        setOutputs(s, list)
    }

    /// Az app kimenetei: üres = minden aktív kimenet; különben csak ezeken szól.
    /// Semmit nem kapcsol be/ki magától: a kikapcsolt eszközre kötött app ott csak akkor szól, ha a user bekapcsolja.
    func setOutputs(_ s: MixerStrip, _ uids: [String]) {
        guard uids != s.outputs else { return }
        recordUndo("Routing")
        s.outputs = uids
        var c = configs[s.key] ?? StripConfig()
        c.output = nil
        c.outputs = uids
        configs[s.key] = c
        activePresetName = nil
        scheduleSave()
        rebuildGraph()
    }

    // MARK: - macOS rendszerhangerő (a kimeneti eszköz hangereje) = fő hangerő

    @Published private(set) var systemVolume: Double = 0.5
    @Published private(set) var systemVolumeAvailable = false
    private let systemVolumeSelector: AudioObjectPropertySelector = 0x766D_7663 // 'vmvc' virtuális fő hangerő

    func readSystemVolume() {
        guard let id = resolvedOutput()?.id,
              let v = try? CA.get(id, systemVolumeSelector, scope: kAudioDevicePropertyScopeOutput, initial: Float32(0)) else {
            if systemVolumeAvailable { systemVolumeAvailable = false; applyGain() }
            return
        }
        if !systemVolumeAvailable { systemVolumeAvailable = true; applyGain() }
        if abs(Double(v) - systemVolume) > 0.001 { systemVolume = Double(v); applyOutputTrims(); syncOutputVolumes() }
    }

    private func hardwareVolume(_ id: AudioObjectID) -> Float32? {
        try? CA.get(id, systemVolumeSelector, scope: kAudioDevicePropertyScopeOutput, initial: Float32(0))
    }

    /// A fő hangerő átvitele a többi aktív kimenet saját hangerejére (pl. Bluetooth hangszóró),
    /// ahogy a macOS is teszi; indításkor is, mert újracsatlakozáskor az eszköz elfelejtheti.
    private func syncOutputVolumes() {
        guard systemVolumeAvailable else { return }
        let x = Float32(systemVolume)
        for d in runningOutputs.dropFirst() where !d.isLoopback {   // a loopback teljes szinten marad
            guard let cur = hardwareVolume(d.id), abs(cur - x) > 0.001 else { continue }
            try? CA.set(d.id, systemVolumeSelector, scope: kAudioDevicePropertyScopeOutput, value: x)
            dlog("Hangerő → \(d.name): \(Int(cur * 100))% → \(Int(x * 100))%")
        }
    }

    func setSystemVolume(_ v: Double) {
        guard let id = resolvedOutput()?.id else { return }
        let x = Float32(min(max(v, 0), 1))
        try? CA.set(id, systemVolumeSelector, scope: kAudioDevicePropertyScopeOutput, value: x)
        systemVolume = Double(x)
        applyOutputTrims()
        syncOutputVolumes()
    }

    private func effectiveGain(_ s: MixerStrip) -> Float {
        s.muted ? 0 : MixerStrip.gain(s.fader)
    }

    private func applyMix() {
        for s in strips {
            for f in s.allFaders { f.outputVolume = effectiveGain(s); f.pan = 0 }
        }
    }

    private func mixChanged(_ s: MixerStrip) {
        applyMix()
        var c = configs[s.key] ?? StripConfig()
        c.fader = s.fader; c.pan = s.pan; c.muted = s.muted; c.solo = s.solo
        configs[s.key] = c
        activePresetName = nil
        scheduleSave()
    }

    // MARK: - Sávok létrehozása, effektek betöltése

    private func syncStrips() {
        var list: [MixerStrip] = [ensureStrip(MixerStrip.systemKey, name: "System Audio", icon: nil)]
        for app in mixerApps {
            let name = app.name == "systemsoundserverd" ? "System Sounds" : app.name
            list.append(ensureStrip(app.key, name: name, icon: app.icon))
        }
        if list.map(\.key) != strips.map(\.key) { strips = list }
        applyMix()
    }

    private func ensureStrip(_ key: String, name: String, icon: NSImage?) -> MixerStrip {
        if let s = store[key] {
            if s.name != name { s.name = name }
            if s.icon == nil, let icon { s.icon = icon }
            return s
        }
        let s = MixerStrip(key: key, name: name, icon: icon, config: configs[key] ?? StripConfig())
        store[key] = s
        return s
    }

    private func loadUnits(_ s: MixerStrip) async {
        guard s.hasChain, let c = configs[s.key] else { return }
        for item in c.inserts {
            if let slot = await tryMakeSlot(item) { s.inserts.append(slot); observe(slot, in: s) }
        }
    }

    private func tryMakeSlot(_ item: ChainItem) async -> EffectSlot? {
        do { return try await makeSlot(item) } catch {
            dlog("Nem tölthető be: \(item.name): \(error.localizedDescription)")
            return nil
        }
    }

    private func makeSlot(_ item: ChainItem) async throws -> EffectSlot {
        let desc = AudioComponentDescription(componentType: item.type, componentSubType: item.subtype,
                                             componentManufacturer: item.manufacturer,
                                             componentFlags: 0, componentFlagsMask: 0)
        let unit = try await AVAudioUnit.instantiate(with: desc, options: [])
        HostTransport.install(on: unit)
        let rate = isRunning ? sampleRate : 48_000
        guard MixEngines.supportsStereo(unit, sampleRate: rate) else {
            throw NSError(domain: "SysAU", code: 1, userInfo: [NSLocalizedDescriptionKey:
                "“\(item.name)” does not support stereo processing, so it cannot be loaded."])
        }
        if let data = item.state,
           let state = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] {
            unit.auAudioUnit.fullState = state
        }
        return EffectSlot(unit: unit, name: item.name, manufacturer: item.maker, bypassed: item.bypassed)
    }

    private func observe(_ slot: EffectSlot, in s: MixerStrip) {
        slotObservers[slot.id] = slot.$bypassed.dropFirst().sink { [weak self, weak s] _ in
            s?.objectWillChange.send()          // a sáv nézetei (pl. a kimenet FX gombja) is frissüljenek
            DispatchQueue.main.async { if let self, let s { self.chainChanged(s) } }
        }
    }

    // MARK: - Effekt műveletek

    static func item(for c: EffectComponent) -> ChainItem {
        ChainItem(type: c.description.componentType, subtype: c.description.componentSubType,
                  manufacturer: c.description.componentManufacturer, name: c.name, maker: c.manufacturer, bypassed: false)
    }

    /// AU effekt betöltése egy sáv további effektjei közé (`replacing` helyére).
    func load(_ item: ChainItem, into s: MixerStrip, replacing old: EffectSlot? = nil) {
        dlog("effekt: \(item.name) → \(s.name)")
        loadingEffect = true
        Task {
            defer { loadingEffect = false }
            do {
                let slot = try await makeSlot(item)
                if let old, let i = s.inserts.firstIndex(where: { $0.id == old.id }) {
                    detach(old, from: s)
                    s.inserts.insert(slot, at: i)
                } else {
                    s.inserts.append(slot)
                }
                observe(slot, in: s)
                rebuildGraph()
                chainChanged(s)
                PluginWindows.shared.show(slot)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func detach(_ slot: EffectSlot, from s: MixerStrip) {
        PluginWindows.shared.close(slot)
        slotObservers[slot.id] = nil
        s.inserts.removeAll { $0.id == slot.id }
    }

    func remove(_ slot: EffectSlot, from s: MixerStrip) {
        detach(slot, from: s)
        rebuildGraph()
        chainChanged(s)
    }

    func moveInsert(_ slot: EffectSlot, in s: MixerStrip, by delta: Int) {
        guard let i = s.inserts.firstIndex(where: { $0.id == slot.id }) else { return }
        let j = i + delta
        guard s.inserts.indices.contains(j) else { return }
        s.inserts.swapAt(i, j)
        rebuildGraph()
        chainChanged(s)
    }

    func openUI(_ slot: EffectSlot) { PluginWindows.shared.show(slot) }

    private func chainChanged(_ s: MixerStrip) {
        activePresetName = nil
        snapshot(s)
        scheduleSave()
    }

    private static func chainItem(_ slot: EffectSlot) -> ChainItem {
        let state = slot.unit.auAudioUnit.fullState.flatMap {
            try? PropertyListSerialization.data(fromPropertyList: $0, format: .binary, options: 0)
        }
        return ChainItem(type: slot.component.componentType, subtype: slot.component.componentSubType,
                         manufacturer: slot.component.componentManufacturer,
                         name: slot.name, maker: slot.manufacturer, bypassed: slot.bypassed, state: state)
    }

    /// Egy sáv aktuális állapota (plugin-állapotokkal) a mentendő konfigurációba.
    private func snapshot(_ s: MixerStrip) {
        var c = StripConfig()
        c.output = nil
        c.outputs = s.outputs
        c.inserts = s.inserts.map(Self.chainItem)
        c.fader = s.fader; c.pan = s.pan; c.muted = s.muted; c.solo = s.solo
        configs[s.key] = c
    }

    private func snapshotAll() { for s in store.values { snapshot(s) } }

    // MARK: - Presetek

    func savePreset(named name: String) {
        snapshotAll()
        presets.removeAll { $0.name == name }
        presets.append(SoundPreset(name: name, strips: configs))
        presets.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        activePresetName = name
        savePresets()
    }

    func loadPreset(_ p: SoundPreset) {
        var newConfigs = p.strips ?? [:]
        if p.strips == nil {
            var m = StripConfig(); m.inserts = p.chain
            newConfigs[MixerStrip.masterKey] = m
        }
        configs = newConfigs
        activePresetName = p.name
        Task {
            for s in store.values {
                for slot in s.slots { detach(slot, from: s) }
                let c = configs[s.key] ?? StripConfig()
                s.fader = c.fader; s.pan = c.pan; s.muted = c.muted; s.solo = c.solo
                if !s.hasChain { s.outputs = c.outputList }
                await loadUnits(s)
            }
            rebuildGraph()
            applyMix()
            saveMixerNow()
            savePresets()
        }
    }

    func deletePreset(_ p: SoundPreset) {
        presets.removeAll { $0.name == p.name }
        if activePresetName == p.name { activePresetName = nil }
        savePresets()
    }

    // MARK: - Eszközök, processzek

    /// Minden valaha látott kimeneti eszköz (UID → név): a jelenlegiek és az emlékezetben lévők
    @Published private(set) var knownDevices: [String: String] =
        UserDefaults.standard.dictionary(forKey: "knownDevices") as? [String: String] ?? [:]

    /// Az összes ismert kimenet UID-je (elérhető + emlékezetben lévő), a jelenlegiek elöl
    var knownOutputUIDs: [String] {
        let now = devices.map(\.uid)
        return now + knownDevices.keys.filter { !now.contains($0) }.sorted()
    }

    /// A user által adott eszköznevek (UID → név)
    @Published private(set) var deviceAliases: [String: String] =
        UserDefaults.standard.dictionary(forKey: "deviceAliases") as? [String: String] ?? [:]
    /// Az ismert eszközök ikonja (a nem csatlakoztatottakhoz is)
    @Published private(set) var knownSymbols: [String: String] =
        UserDefaults.standard.dictionary(forKey: "knownSymbols") as? [String: String] ?? [:]
    /// Átnevezés alatt álló eszköz (a fő ablak kérdezi meg az új nevet)
    @Published var renamingUID: String?

    /// Egy eszköz megjelenített neve: a user által adott, különben a rendszerbeli
    func displayName(_ uid: String) -> String {
        if let a = deviceAliases[uid] { return a }
        if let d = devices.first(where: { $0.uid == uid }) { return d.name }
        if let n = knownDevices[uid], n != uid { return n }
        if let mac = Self.bluetoothAddress(uid) { return "Bluetooth " + mac.suffix(5) }
        return "Unknown device"
    }

    /// A Bluetooth-eszközök UID-je a MAC-címükkel kezdődik („C4-30-18-98-C1-9E:output”)
    static func bluetoothAddress(_ uid: String) -> String? {
        let head = String(uid.prefix(17))
        return head.range(of: #"^([0-9A-F]{2}-){5}[0-9A-F]{2}$"#, options: .regularExpression) != nil ? head : nil
    }

    func originalName(_ uid: String) -> String { knownDevices[uid] ?? uid }

    func renameDevice(_ uid: String, to name: String) {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if n.isEmpty || n == knownDevices[uid] { deviceAliases[uid] = nil } else { deviceAliases[uid] = n }
        defaults.set(deviceAliases, forKey: "deviceAliases")
        refreshDevices()
    }

    /// Emlékezetben lévő (nem csatlakoztatott) eszközök
    var ghostDevices: [(uid: String, name: String, symbol: String)] {
        knownDevices.keys.filter { uid in !devices.contains { $0.uid == uid } }.sorted()
            .map { ($0, displayName($0), knownSymbols[$0] ?? (Self.bluetoothAddress($0) != nil ? "headphones" : "hifispeaker")) }
    }

    /// Egy emlékezetben lévő eszköz elfelejtése (a bekötések megmaradnak az appokban, de nem látszanak)
    func forgetDevice(_ uid: String) {
        guard !devices.contains(where: { $0.uid == uid }) else { return }
        knownDevices[uid] = nil
        defaults.set(knownDevices, forKey: "knownDevices")
    }

    func refreshDevices() {
        let raw = OutputDevice.all()
        var known = knownDevices, symbols = knownSymbols
        for d in raw { known[d.uid] = d.name; symbols[d.uid] = d.symbol }
        if known != knownDevices {
            knownDevices = known
            defaults.set(known, forKey: "knownDevices")
        }
        if symbols != knownSymbols {
            knownSymbols = symbols
            defaults.set(symbols, forKey: "knownSymbols")
        }
        devices = raw.map { d in
            guard let alias = deviceAliases[d.uid] else { return d }
            return OutputDevice(id: d.id, uid: d.uid, name: alias, transport: d.transport)
        }
        // minden eszköznek legyen AU lánca (kimenet-sáv)
        for d in devices where store[MixerStrip.outputPrefix + d.uid] == nil {
            let key = MixerStrip.outputPrefix + d.uid
            let s = MixerStrip(key: key, name: d.name, icon: nil, config: configs[key] ?? StripConfig())
            store[key] = s
            if !restoring { Task { await loadUnits(s); if !s.inserts.isEmpty { rebuildGraph() } } }
        }
    }

    func selectOutput(_ device: OutputDevice?) { outputUID = device?.uid }
    func selectOutput(uid: String?) { outputUID = uid }

    func refreshProcesses() {
        let procs = AudioProcess.all()
        let apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }

        // Segédfolyamatok hozzárendelése a "szülő" apphoz a bundle ID előtagja alapján
        func ownerApp(_ p: AudioProcess) -> NSRunningApplication? {
            if let a = NSRunningApplication(processIdentifier: p.pid), a.activationPolicy == .regular { return a }
            var best: NSRunningApplication?
            for a in apps {
                guard let bid = a.bundleIdentifier, p.bundleID.hasPrefix(bid + ".") || p.bundleID == bid else { continue }
                if (best?.bundleIdentifier?.count ?? 0) < bid.count { best = a }
            }
            if best == nil, p.bundleID.hasPrefix("com.apple.WebKit") {
                best = apps.first { $0.bundleIdentifier == "com.apple.Safari" }
            }
            return best
        }

        var groups: [String: (name: String, icon: NSImage?, ids: [AudioObjectID], playing: Bool)] = [:]
        let ownBundle = Bundle.main.bundleIdentifier ?? "hu.ekidio.SysAU"
        for p in procs where p.bundleID != ownBundle {
            let owner = ownerApp(p)
            let key = owner?.bundleIdentifier ?? (p.bundleID.isEmpty ? "pid.\(p.pid)" : p.bundleID)
            if key == ownBundle { continue }
            var g = groups[key] ?? (owner?.localizedName ?? p.name, owner?.icon ?? p.icon, [], false)
            g.ids.append(p.id)
            g.playing = g.playing || p.isPlaying
            groups[key] = g
        }
        for (key, g) in groups where g.playing { seenApps.insert(key) }

        var list = groups
            .filter { seenApps.contains($0.key) || configs[$0.key] != nil }
            .map { MixerApp(key: $0.key, name: $0.value.name, icon: $0.value.icon,
                            processIDs: $0.value.ids.sorted(), isPlaying: $0.value.playing) }
        // Ha egy app elhallgat (és eltűnik a hangfolyamata), a sávja és a bekötése marad:
        // a már látott appok, és amiket a user bekötött/némított, mindig látszanak.
        let pinned = configs.filter { !$0.value.outputList.isEmpty || $0.value.muted }.map(\.key)
        for key in seenApps.union(pinned) where groups[key] == nil {
            guard key != MixerStrip.systemKey, key != MixerStrip.masterKey,
                  !key.hasPrefix(MixerStrip.outputPrefix), !key.hasPrefix("pid.") else { continue }
            let (name, icon) = Self.appInfo(key, cached: store[key])
            list.append(MixerApp(key: key, name: name, icon: icon, processIDs: [], isPlaying: false))
        }
        list = list
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        if list != mixerApps {
            mixerApps = list
            syncStrips()
        }

        // Ha változott az appsávok köre vagy egy app processzei, a tapeket újra kell építeni
        if isRunning {
            let wanted = tapGroups()
            if wanted.map(\.key) != tappedKeys || wanted.map(\.processIDs) != tappedProcessIDs { scheduleRestart() }
        }
    }

    /// Levehető-e az app a listáról: csak ha most nincs hangfolyamata (nem fut)
    func canRemoveApp(_ s: MixerStrip) -> Bool {
        mixerApps.first { $0.key == s.key }?.processIDs.isEmpty == true
    }

    /// Nem futó app levétele a listáról: a bekötése és a némítása törlődik (ezek tartanák bent),
    /// a hangereje megmarad. Ha az app újra hangot nyit, magától visszakerül.
    func removeApp(_ s: MixerStrip) {
        guard canRemoveApp(s) else { return }
        recordUndo("Remove App")
        s.outputs = []
        s.muted = false
        snapshot(s)
        seenApps.remove(s.key)
        activePresetName = nil
        scheduleSave()
        refreshProcesses()
        dlog("App levéve a listáról: \(s.key)")
    }

    /// Név és ikon egy éppen hang nélküli apphoz (a meglévő sávból vagy a telepített appból).
    private static func appInfo(_ key: String, cached: MixerStrip?) -> (String, NSImage?) {
        if let c = cached { return (c.name, c.icon) }
        if let a = NSRunningApplication.runningApplications(withBundleIdentifier: key).first {
            return (a.localizedName ?? key, a.icon)
        }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: key) {
            return (FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: ""),
                    NSWorkspace.shared.icon(forFile: url.path))
        }
        return (key, nil)
    }

    private func installListeners() {
        let selectors = [kAudioHardwarePropertyDefaultOutputDevice, kAudioHardwarePropertyDevices]
        for sel in selectors {
            var addr = CA.address(sel)
            let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
                Task { @MainActor in self?.hardwareChanged(sel) }
            }
            AudioObjectAddPropertyListenerBlock(CA.system, &addr, DispatchQueue.main, block)
            listeners.append((sel, block))
        }
    }

    private func hardwareChanged(_ sel: AudioObjectPropertySelector) {
        refreshDevices()
        if isRunning, sel == kAudioDevicePropertyNominalSampleRate {
            let rates = runningOutputs.compactMap { try? CA.get($0.id, kAudioDevicePropertyNominalSampleRate, initial: Float64(0)) }
            if rates.contains(where: { $0 > 0 && abs($0 - tap.sampleRate) > 1 }) {
                dlog("Mintavételi frekvencia változott (\(rates.map { Int($0) }) Hz, futó: \(Int(tap.sampleRate))) → újraindítás")
                scheduleRestart(after: 0.5)
            }
            return
        }
        // ha egy kimenet eltűnt / visszajött (pl. Bluetooth), az aggregate-et újra kell építeni
        if isRunning, activeOutputs.map(\.uid) != runningOutputs.map(\.uid) { scheduleRestart(after: 0.3) }
    }

    // MARK: - Megbízhatóság: alvás/ébredés, mintavételi frekvencia, elakadt hang

    /// A futó kimeneti eszközök mintavételi frekvenciáját figyeljük (pl. Audio MIDI Setupban átállítják)
    private var deviceListeners: [(AudioObjectID, AudioObjectPropertyListenerBlock)] = []

    private func watchRunningDevices() {
        unwatchRunningDevices()
        for d in runningOutputs {
            var addr = CA.address(kAudioDevicePropertyNominalSampleRate)
            let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
                Task { @MainActor in self?.hardwareChanged(kAudioDevicePropertyNominalSampleRate) }
            }
            if AudioObjectAddPropertyListenerBlock(d.id, &addr, DispatchQueue.main, block) == noErr {
                deviceListeners.append((d.id, block))
            }
        }
    }

    private func unwatchRunningDevices() {
        for (id, block) in deviceListeners {
            var addr = CA.address(kAudioDevicePropertyNominalSampleRate)
            AudioObjectRemovePropertyListenerBlock(id, &addr, DispatchQueue.main, block)
        }
        deviceListeners = []
    }

    private func installPowerObservers() {
        let nc = NSWorkspace.shared.notificationCenter
        nc.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in dlog("Alvás") }
        }
        nc.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            // ébredés után az eszközök (főleg a Bluetooth) újra felállnak → a hangútvonalat újraépítjük
            Task { @MainActor in
                guard let self, self.isOn else { return }
                dlog("Ébredés → újraindítás")
                self.scheduleRestart(after: 2.0)
            }
        }
    }

    /// Mi akadályozza a hangot (a fejléc figyelmeztetése); nil = minden rendben
    enum AudioProblem: Equatable {
        case noPermission
        case notRunning
        case stalled

        var title: String {
            switch self {
            case .noPermission: "No permission to capture audio"
            case .notRunning: "Audio engine is not running"
            case .stalled: "No audio is coming through"
            }
        }
        var detail: String {
            switch self {
            case .noPermission:
                "Conduit needs System Audio Recording access: System Settings → Privacy & Security → Screen & System Audio Recording."
            case .notRunning: "Conduit is on, but the audio engine could not start. Try restarting it."
            case .stalled: "An app is playing, but the audio engine is not processing it. Try restarting it."
            }
        }
    }
    @Published private(set) var audioProblem: AudioProblem?

    private struct IOWatch {
        var callbacks: Int
        var since = Date()
        var autoRestarted: Date?
    }
    private var ioWatch = IOWatch(callbacks: 0)
    private var lastAutoRestart: Date?
    private var permissionChecked = Date.distantPast
    private var permissionDenied = false

    /// Másodpercenként: van-e engedély, fut-e a motor, és ha egy app szól, halad-e az IO.
    /// Ha az IO elakad, egyszer magától újraindít (ugyanazzal a bekötéssel); ha újra elakad, csak jelez.
    private func checkHealth() {
        guard isOn, !restoring else { setProblem(nil); return }
        if Date().timeIntervalSince(permissionChecked) > 5 {
            permissionChecked = Date()
            permissionDenied = audioCapturePermissionStatus() == 1
        }
        if permissionDenied { setProblem(.noPermission); return }
        guard isRunning else {
            setProblem(pendingRestart == nil ? .notRunning : nil)
            return
        }
        let n = core.callbacks
        if n != ioWatch.callbacks {
            ioWatch.callbacks = n
            ioWatch.since = Date()
            if audioProblem == .stalled { setProblem(nil) }
            return
        }
        // csend: az IO csak akkor fut, ha szól valami – ha senki nem játszik le, ez nem hiba
        guard mixerApps.contains(where: \.isPlaying) else { ioWatch.since = Date(); setProblem(nil); return }
        guard Date().timeIntervalSince(ioWatch.since) > 3 else { return }
        if lastAutoRestart.map({ Date().timeIntervalSince($0) > 60 }) ?? true {
            lastAutoRestart = Date()
            dlog("Az IO elakadt (\(n) ciklus), pedig szól app → újraindítás")
            restartIfRunning()
        } else {
            setProblem(.stalled)
        }
    }

    private func setProblem(_ p: AudioProblem?) {
        if audioProblem != p {
            audioProblem = p
            if let p { dlog("Figyelmeztetés: \(p.title)") }
        }
    }

    /// A figyelmeztetés „Restart” gombja
    func restartAudio() {
        guard isOn else { return }
        dlog("Újraindítás (kézi)")
        pendingRestart?.cancel()
        stop()
        start()
        ioWatch = IOWatch(callbacks: core.callbacks)
        setProblem(nil)
    }

    func openPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - Bekapcsolás: a mérők egyszer végigsöpörnek (mint egy analóg rack)

    private func runBootSweep() {
        guard isRunning else { return }
        dlog("Bekapcsolási animáció")
        bootDate = Date()
        let steps = 12
        for i in 1...steps {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25 + Double(i) * 0.03) { [weak self] in
                guard let self, self.isRunning else { return }
                let v = Float(i) / Float(steps)
                self.core.peakL = max(self.core.peakL, v); self.core.peakR = max(self.core.peakR, v)
                for t in 0..<RenderCore.maxTaps { self.core.tapPeaks[t] = max(self.core.tapPeaks[t], v * 0.9) }
                for d in 0..<self.runningOutputs.count { self.core.outPeaks[d] = max(self.core.outPeaks[d], v) }
            }
        }
    }

    // MARK: - Visszavonás (⌘Z / ⇧⌘Z): bekötések, hangerő, némítás, kimenetek

    private struct StripState: Equatable {
        var outputs: [String]
        var fader: Float
        var muted: Bool
    }
    private struct MixState: Equatable {
        var strips: [String: StripState]
        var outputUID: String?
        var extraOutputs: [String]
    }
    private var undoStack: [(name: String, state: MixState)] = []
    private var redoStack: [(name: String, state: MixState)] = []
    private var undoCoalesceKey: String?
    private var undoCoalesceTime = Date.distantPast
    private var applyingUndo = false
    @Published private(set) var undoName: String?
    @Published private(set) var redoName: String?

    private func currentMixState() -> MixState {
        var m: [String: StripState] = [:]
        for (k, s) in store where !s.hasChain { m[k] = StripState(outputs: s.outputs, fader: s.fader, muted: s.muted) }
        return MixState(strips: m, outputUID: outputUID, extraOutputs: extraOutputs)
    }

    /// A változtatás előtti állapot mentése. Az egymást gyorsan követő azonos lépések (fader húzás, görgetés) egy lépésnek számítanak.
    private func recordUndo(_ name: String, coalesce key: String? = nil) {
        guard !applyingUndo, !restoring else { return }
        let now = Date()
        defer { undoCoalesceKey = key; undoCoalesceTime = now }
        if let key, key == undoCoalesceKey, now.timeIntervalSince(undoCoalesceTime) < 0.8 { return }
        undoStack.append((name, currentMixState()))
        if undoStack.count > 100 { undoStack.removeFirst() }
        redoStack.removeAll()
        updateUndoNames()
    }

    func undo() {
        guard let e = undoStack.popLast() else { return }
        redoStack.append((e.name, currentMixState()))
        applyMixState(e.state)
        updateUndoNames()
    }

    func redo() {
        guard let e = redoStack.popLast() else { return }
        undoStack.append((e.name, currentMixState()))
        applyMixState(e.state)
        updateUndoNames()
    }

    private func updateUndoNames() {
        undoName = undoStack.last?.name
        redoName = redoStack.last?.name
        undoCoalesceKey = nil
    }

    private func applyMixState(_ st: MixState) {
        applyingUndo = true
        defer { applyingUndo = false }
        var routing = false
        for (k, v) in st.strips {
            guard let s = store[k] else { continue }
            var c = configs[k] ?? StripConfig()
            if s.outputs != v.outputs {
                s.outputs = v.outputs
                c.output = nil; c.outputs = v.outputs
                routing = true
            }
            s.fader = v.fader; s.muted = v.muted
            c.fader = v.fader; c.muted = v.muted
            configs[k] = c
        }
        applyMix()
        if extraOutputs != st.extraOutputs { extraOutputs = st.extraOutputs }
        if outputUID != st.outputUID { outputUID = st.outputUID }
        activePresetName = nil
        scheduleSave()
        if routing { rebuildGraph() }
    }

    // MARK: - Élő adatok (szintmérők)

    private func startLive() {
        liveTimer?.invalidate()
        liveTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 24, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tickLive() }
        }
    }

    private func stopLive() {
        liveTimer?.invalidate()
        liveTimer = nil
        live.left = 0
        live.right = 0
        live.stripLevels = [:]
        live.outputLevels = [:]
    }

    /// Nyitva van-e a menüsoros panel (akkor is kellenek az élő szintek)
    var menuPanelVisible = false
    /// Látszik-e a fő ablak: ha nem, a szintmérők nem frissítik a felületet (nem fogyaszt CPU-t)
    var mainWindowVisible = false {
        didSet {
            // a bekapcsolási animáció akkor fut, amikor először látszik is az ablak
            if mainWindowVisible, bootWaiting { bootWaiting = false; runBootSweep() }
            guard mainWindowVisible != oldValue, !mainWindowVisible, !menuPanelVisible else { return }
            live.left = 0; live.right = 0; live.stripLevels = [:]; live.outputLevels = [:]
        }
    }

    private func tickLive() {
        guard mainWindowVisible || menuPanelVisible else {
            core.peakL = 0; core.peakR = 0
            for t in 0..<RenderCore.maxTaps { core.tapPeaks[t] = 0 }
            for d in 0..<runningOutputs.count { core.outPeaks[d] = 0 }
            return
        }
        // a lecsengő értékek egy küszöb alatt nullák, és csak változáskor frissítünk –
        // így csendben a felület nem rajzol újra feleslegesen
        func decay(_ p: Float, _ old: Float) -> Float { let v = max(p, old * 0.82); return v < 0.0002 ? 0 : v }
        let l = core.peakL, r = core.peakR
        core.peakL = 0; core.peakR = 0
        let nl = decay(l, live.left), nr = decay(r, live.right)
        if nl != live.left { live.left = nl }
        if nr != live.right { live.right = nr }

        var levels: [String: Float] = [:]
        let keys = [MixerStrip.systemKey] + tappedKeys
        for (t, key) in keys.enumerated() where t < RenderCore.maxTaps {
            let p = core.tapPeaks[t]
            core.tapPeaks[t] = 0
            let g = store[key].map { effectiveGain($0) } ?? 1
            levels[key] = decay(p * g, live.stripLevels[key] ?? 0)
        }
        if levels != live.stripLevels { live.stripLevels = levels }

        var outLevels: [String: Float] = [:]
        for (d, dev) in runningOutputs.enumerated() {
            let p = core.outPeaks[d]
            core.outPeaks[d] = 0
            outLevels[dev.uid] = decay(p, live.outputLevels[dev.uid] ?? 0)
        }
        if outLevels != live.outputLevels { live.outputLevels = outLevels }
    }

    // MARK: - Mentés

    private let defaults = UserDefaults.standard

    private func saveSettings() {
        guard !restoring else { return }
        defaults.set(isOn, forKey: "isOn")
        defaults.set(outputUID, forKey: "outputUID")
        defaults.set(volume, forKey: "volume")
        defaults.set(boost, forKey: "boost")
        defaults.set(balance, forKey: "balance")
        defaults.set(extraOutputs, forKey: "extraOutputs")
        if let data = try? JSONEncoder().encode(trims) { defaults.set(data, forKey: "outputTrims") }
    }

    private func scheduleSave() {
        pendingSave?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.saveMixerNow() }
        pendingSave = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    private func saveMixerNow() {
        guard !restoring, let data = try? JSONEncoder().encode(configs) else { return }
        defaults.set(data, forKey: "mixer")
        defaults.set(activePresetName, forKey: "activePreset")
    }

    private func savePresets() {
        if let data = try? JSONEncoder().encode(presets) { defaults.set(data, forKey: "presets") }
        defaults.set(activePresetName, forKey: "activePreset")
    }

    private func loadSettings() {
        outputUID = defaults.string(forKey: "outputUID")
        if defaults.object(forKey: "volume") != nil { volume = defaults.double(forKey: "volume") }
        boost = defaults.bool(forKey: "boost")
        balance = defaults.double(forKey: "balance")
        extraOutputs = defaults.stringArray(forKey: "extraOutputs") ?? []
        if let data = defaults.data(forKey: "outputTrims"),
           let t = try? JSONDecoder().decode([String: OutputTrim].self, from: data) { trims = t }
        // emlékezetben lévő eszközök: amikhez már volt beállítás (akkor is, ha most nincsenek csatlakoztatva)
        var known = knownDevices
        for uid in Array(trims.keys) + extraOutputs + [outputUID].compactMap({ $0 }) where known[uid] == nil {
            known[uid] = uid
        }
        if known != knownDevices { knownDevices = known; defaults.set(known, forKey: "knownDevices") }
        if let data = defaults.data(forKey: "mixer"), let c = try? JSONDecoder().decode([String: StripConfig].self, from: data) {
            configs = c
        } else {
            // régi formátum: egyetlen lánc → Master; app hangerő/némítás → appsávok
            if let data = defaults.data(forKey: "sound"), let s = try? JSONDecoder().decode(SoundPreset.self, from: data),
               !s.chain.isEmpty {
                var m = StripConfig(); m.inserts = s.chain
                configs[MixerStrip.masterKey] = m
            }
            let gains = (defaults.dictionary(forKey: "appGains") as? [String: Double]) ?? [:]
            let muted = Set(defaults.stringArray(forKey: "appMuted") ?? [])
            for key in Set(gains.keys).union(muted) {
                var c = StripConfig()
                if let g = gains[key] { c.fader = sqrt(Float(g) / 2) }
                c.muted = muted.contains(key)
                configs[key] = c
            }
        }
        if let data = defaults.data(forKey: "presets"), let p = try? JSONDecoder().decode([SoundPreset].self, from: data) {
            presets = p
        }
        activePresetName = defaults.string(forKey: "activePreset")
    }
}
