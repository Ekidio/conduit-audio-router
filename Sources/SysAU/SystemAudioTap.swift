import AVFoundation
import CoreAudio
import os

/// A valós idejű (IO szál) feldolgozás közös állapota. Az IO szálon nincs allokáció és nincs blokkoló zár.
///
/// Több kimenet: az aggregate eszközben az első aleszköz a fő (óra), a többi drift-kompenzált.
/// Minden kimenet ugyanazt a fő keveréket kapja (+ a csak rá irányított appok saját keverékét),
/// saját szinttel és késleltetéssel (pl. a beépített hangszórót késleltetjük a Bluetooth-hoz).
final class RenderCore {
    static let maxFrames = 4096
    static let maxTaps = 32
    static let maxOutputs = 4
    /// Késleltető gyűrűpuffer kimenetenként (2^16 minta ≈ 1,36 s @ 48 kHz)
    static let delayCap = 1 << 16
    static var maxDelayFrames: Int { delayCap - maxFrames }

    /// Sávonkénti bemenet (tap k → bal: 2k, jobb: 2k+1), a hozzá tartozó forrás-node olvassa.
    let stripBuf = UnsafeMutablePointer<Float>.allocate(capacity: RenderCore.maxTaps * 2 * RenderCore.maxFrames)
    /// A fő keverék (minden kimenetre)
    let mixL = UnsafeMutablePointer<Float>.allocate(capacity: RenderCore.maxFrames)
    let mixR = UnsafeMutablePointer<Float>.allocate(capacity: RenderCore.maxFrames)
    /// Kimenetenkénti saját keverék (csak arra a kimenetre irányított appok)
    private let busBuf = UnsafeMutablePointer<Float>.allocate(capacity: RenderCore.maxOutputs * 2 * RenderCore.maxFrames)
    /// Kimenetenkénti kész jel (késleltetés után)
    private let devBuf = UnsafeMutablePointer<Float>.allocate(capacity: RenderCore.maxOutputs * 2 * RenderCore.maxFrames)
    private let ring = UnsafeMutablePointer<Float>.allocate(capacity: RenderCore.maxOutputs * 2 * RenderCore.delayCap)
    private var writePos = [Int](repeating: 0, count: RenderCore.maxOutputs)
    private var busRendered = [Bool](repeating: false, count: RenderCore.maxOutputs)
    let renderABL = AudioBufferList.allocate(maximumBuffers: 2)
    private let lock = UnsafeMutablePointer<os_unfair_lock>.allocate(capacity: 1)

    /// Tapenkénti csúcsérték (sáv-szintmérők, fader előtt). IO szálról írva.
    let tapPeaks = UnsafeMutablePointer<Float>.allocate(capacity: RenderCore.maxTaps)
    /// Hány tap van az aggregate eszközben (csak leállított IO mellett változik).
    var tapCount = 1

    // Kimenetek (csak leállított IO mellett változik)
    private(set) var outputCount = 1
    private var chanOffset = [Int](repeating: 0, count: RenderCore.maxOutputs)
    private var chanCount = [Int](repeating: 2, count: RenderCore.maxOutputs)

    /// Kimenetenkénti szint és késleltetés (mintában) – a fő szálról bármikor írható.
    let outGain = UnsafeMutablePointer<Float>.allocate(capacity: RenderCore.maxOutputs)
    let outDelay = UnsafeMutablePointer<Int>.allocate(capacity: RenderCore.maxOutputs)
    /// Kimenetenkénti csúcsérték (szintjelző)
    let outPeaks = UnsafeMutablePointer<Float>.allocate(capacity: RenderCore.maxOutputs)

    /// A fő keverék és a kimenetenkénti keverékek render blokkjai (a zár alatt cserélődnek)
    var renderBlock: AVAudioEngineManualRenderingBlock?
    var busBlocks = [AVAudioEngineManualRenderingBlock?](repeating: nil, count: RenderCore.maxOutputs)

    var gainL: Float = 1
    var gainR: Float = 1

    // Mért szinkron: teszt-hang (rövid zajlöket) adott kimenetre, adott mintapozícióban (késleltetés után)
    /// Az IO szál mintaszámlálója (a lejátszott minták száma az indulás óta)
    private(set) var sampleClock: Int64 = 0
    /// Kimenetenként: mikor szóljon a teszt-hang (mintapozíció); -1 = nincs
    let testAt = UnsafeMutablePointer<Int64>.allocate(capacity: RenderCore.maxOutputs)
    /// Teszt-hang: kimenetenként más zajminta (~21 ms), így a felvételben mindegyik külön megtalálható
    static let burstLen = 1024
    private let burstBuf = UnsafeMutablePointer<Float>.allocate(capacity: RenderCore.maxOutputs * RenderCore.burstLen)
    func burst(_ d: Int) -> UnsafeMutablePointer<Float> { burstBuf + d * Self.burstLen }
    /// Mérés közben a műsor némítva (csak a teszt-hangok szólnak)
    var testMute = false

    var peakL: Float = 0
    var peakR: Float = 0

    // Diagnosztika
    var callbacks = 0
    var lastInBuffers = 0
    var lastOutChannels = 0

    init() {
        lock.initialize(to: os_unfair_lock())
        for p in [mixL, mixR] { p.initialize(repeating: 0, count: Self.maxFrames) }
        stripBuf.initialize(repeating: 0, count: Self.maxTaps * 2 * Self.maxFrames)
        busBuf.initialize(repeating: 0, count: Self.maxOutputs * 2 * Self.maxFrames)
        devBuf.initialize(repeating: 0, count: Self.maxOutputs * 2 * Self.maxFrames)
        ring.initialize(repeating: 0, count: Self.maxOutputs * 2 * Self.delayCap)
        tapPeaks.initialize(repeating: 0, count: Self.maxTaps)
        outGain.initialize(repeating: 1, count: Self.maxOutputs)
        outDelay.initialize(repeating: 0, count: Self.maxOutputs)
        outPeaks.initialize(repeating: 0, count: Self.maxOutputs)
        testAt.initialize(repeating: -1, count: Self.maxOutputs)
        for d in 0..<Self.maxOutputs {
            var rng = SeededRandom(seed: 0x5EED &+ UInt64(d) &* 7919)
            let fade = 32
            for i in 0..<Self.burstLen {
                let edge = min(i, Self.burstLen - 1 - i)
                let env: Float = edge < fade ? 0.5 - 0.5 * cos(Float.pi * Float(edge) / Float(fade)) : 1
                burst(d)[i] = rng.next(-1, 1) * env * 0.4
            }
        }
    }

    deinit {
        [stripBuf, mixL, mixR, busBuf, devBuf, ring, tapPeaks, outGain, outPeaks].forEach { $0.deallocate() }
        outDelay.deallocate()
        testAt.deallocate()
        burstBuf.deallocate()
        free(renderABL.unsafeMutablePointer)
        lock.deallocate()
    }

    @inline(__always) func stripL(_ k: Int) -> UnsafeMutablePointer<Float> { stripBuf + (2 * k) * Self.maxFrames }
    @inline(__always) func stripR(_ k: Int) -> UnsafeMutablePointer<Float> { stripBuf + (2 * k + 1) * Self.maxFrames }
    @inline(__always) private func busL(_ d: Int) -> UnsafeMutablePointer<Float> { busBuf + (2 * d) * Self.maxFrames }
    @inline(__always) private func busR(_ d: Int) -> UnsafeMutablePointer<Float> { busBuf + (2 * d + 1) * Self.maxFrames }
    @inline(__always) private func devL(_ d: Int) -> UnsafeMutablePointer<Float> { devBuf + (2 * d) * Self.maxFrames }
    @inline(__always) private func devR(_ d: Int) -> UnsafeMutablePointer<Float> { devBuf + (2 * d + 1) * Self.maxFrames }
    @inline(__always) private func ringL(_ d: Int) -> UnsafeMutablePointer<Float> { ring + (2 * d) * Self.delayCap }
    @inline(__always) private func ringR(_ d: Int) -> UnsafeMutablePointer<Float> { ring + (2 * d + 1) * Self.delayCap }

    func withRenderLock(_ body: () -> Void) {
        os_unfair_lock_lock(lock)
        body()
        os_unfair_lock_unlock(lock)
    }

    /// A kimenetek csatornaelrendezése az aggregate kimeneti listájában (leállított IO mellett hívandó).
    func configureOutputs(channelCounts: [Int]) {
        outputCount = max(1, min(channelCounts.count, Self.maxOutputs))
        var off = 0
        for d in 0..<outputCount {
            chanOffset[d] = off
            chanCount[d] = max(channelCounts[d], 0)
            off += chanCount[d]
            writePos[d] = 0
        }
        ring.update(repeating: 0, count: Self.maxOutputs * 2 * Self.delayCap)
    }

    @inline(__always) private func render(_ block: AVAudioEngineManualRenderingBlock, frames: Int,
                                          _ L: UnsafeMutablePointer<Float>, _ R: UnsafeMutablePointer<Float>) -> Bool {
        let bytes = UInt32(frames * 4)
        renderABL[0] = AudioBuffer(mNumberChannels: 1, mDataByteSize: bytes, mData: L)
        renderABL[1] = AudioBuffer(mNumberChannels: 1, mDataByteSize: bytes, mData: R)
        var err: OSStatus = noErr
        return block(AVAudioFrameCount(frames), renderABL.unsafeMutablePointer, &err) == .success
    }

    /// IO szál. A bemeneti lista utolsó `tapCount` buffere a tapeké (sorrendben); mindegyik a saját sávjába kerül,
    /// majd a mixer-graphok (sávok effektjei, faderek, master) keverik őket, végül minden kimenet
    /// megkapja a saját (szintezett, késleltetett) jelét.
    func process(input: UnsafeMutableAudioBufferListPointer, output: UnsafeMutableAudioBufferListPointer) {
        callbacks &+= 1
        lastInBuffers = input.count
        guard let first = output.first, first.mNumberChannels > 0 else { return }
        let frames = min(Int(first.mDataByteSize) / (Int(first.mNumberChannels) * 4), Self.maxFrames)
        guard frames > 0 else { return }

        // 1) Tapek szétosztása a sávokba
        let taps = min(tapCount, input.count, Self.maxTaps)
        let base = input.count - taps
        for t in 0..<taps {
            let L = stripL(t), R = stripR(t)
            let buf = input[base + t]
            let n = Int(buf.mNumberChannels)
            guard let data = buf.mData?.assumingMemoryBound(to: Float.self), n > 0 else {
                L.update(repeating: 0, count: frames); R.update(repeating: 0, count: frames)
                continue
            }
            let avail = min(frames, Int(buf.mDataByteSize) / (n * 4))
            let rOff = n > 1 ? 1 : 0
            var peak: Float = 0
            for i in 0..<avail {
                let l = data[i * n], r = data[i * n + rOff]
                L[i] = l; R[i] = r
                peak = max(peak, abs(l), abs(r))
            }
            if avail < frames {
                (L + avail).update(repeating: 0, count: frames - avail)
                (R + avail).update(repeating: 0, count: frames - avail)
            }
            tapPeaks[t] = max(tapPeaks[t], peak)
        }

        // 2) Mixer-graphok (ha épp átépítés zajlik, csend)
        let outs = outputCount
        var rendered = false
        for d in 0..<outs { busRendered[d] = false }
        if os_unfair_lock_trylock(lock) {
            if let block = renderBlock { rendered = render(block, frames: frames, mixL, mixR) }
            for d in 0..<outs {
                if let block = busBlocks[d] { busRendered[d] = render(block, frames: frames, busL(d), busR(d)) }
            }
            os_unfair_lock_unlock(lock)
        }
        if !rendered {
            mixL.update(repeating: 0, count: frames)
            mixR.update(repeating: 0, count: frames)
        }

        // 3) Kimenetenként: fő keverék + saját keverék, hangerő/balansz, szint, késleltetés
        let gL = testMute ? 0 : gainL, gR = testMute ? 0 : gainR
        let mask = Self.delayCap - 1
        for d in 0..<outs {
            let og = outGain[d]
            let delay = min(max(outDelay[d], 0), Self.maxDelayFrames)
            // a kimenet saját engine-je (ha van) már tartalmazza a fő keveréket + a kimenet AU láncát
            let own = busRendered[d]
            let bL = busL(d), bR = busR(d), oL = devL(d), oR = devR(d), rL = ringL(d), rR = ringR(d)
            var w = writePos[d]
            var pL: Float = 0, pR: Float = 0, mL: Float = 0, mR: Float = 0
            for i in 0..<frames {
                var l = own ? bL[i] : mixL[i], r = own ? bR[i] : mixR[i]
                l *= gL; r *= gR
                mL = max(mL, abs(l)); mR = max(mR, abs(r))      // a keverék (kimeneti szint előtt) – master mérő
                l *= og; r *= og
                pL = max(pL, abs(l)); pR = max(pR, abs(r))
                rL[w] = l; rR[w] = r
                let rd = (w - delay) & mask
                oL[i] = rL[rd]; oR[i] = rR[rd]
                w = (w + 1) & mask
            }
            writePos[d] = w
            // teszt-hang (a késleltetés után, hogy a mérés az eszköz saját késését adja)
            let at = testAt[d]
            if at >= 0 {
                let from = Int(at - sampleClock)
                if from < frames && from + Self.burstLen > 0 {
                    let b = burst(d)
                    for i in max(from, 0)..<min(frames, from + Self.burstLen) {
                        oL[i] += b[i - from]; oR[i] += b[i - from]
                    }
                }
            }
            outPeaks[d] = max(outPeaks[d], pL, pR)
            if d == 0 {
                peakL = max(peakL, mL)
                peakR = max(peakR, mR)
            }
        }

        // 4) Kiírás: az aggregate kimeneti csatornái aleszközönként, sorban
        var g = 0
        for buf in output {
            let n = Int(buf.mNumberChannels)
            guard let data = buf.mData?.assumingMemoryBound(to: Float.self), n > 0 else { g += n; continue }
            let bufFrames = min(frames, Int(buf.mDataByteSize) / (n * 4))
            for c in 0..<n {
                let ch = g + c
                var dev = -1
                for d in 0..<outs where ch >= chanOffset[d] && ch < chanOffset[d] + chanCount[d] { dev = d; break }
                if dev < 0 {
                    for i in 0..<bufFrames { data[i * n + c] = 0 }
                    continue
                }
                let local = ch - chanOffset[dev]
                let L = devL(dev), R = devR(dev)
                if chanCount[dev] == 1 {
                    for i in 0..<bufFrames { data[i * n + c] = 0.5 * (L[i] + R[i]) }
                } else if local == 0 {
                    for i in 0..<bufFrames { data[i * n + c] = L[i] }
                } else if local == 1 {
                    for i in 0..<bufFrames { data[i * n + c] = R[i] }
                } else {
                    for i in 0..<bufFrames { data[i * n + c] = 0 }
                }
            }
            g += n
        }
        lastOutChannels = g
        sampleClock &+= Int64(frames)
    }
}

/// Core Audio process tapek + privát aggregate eszköz (tapek + kimeneti eszköz) + IOProc.
/// Tap 0 („System Audio” sáv): minden hang, kivéve a saját processzt és az appsávokat.
/// Tap 1…: egy-egy app saját sávja. Mindegyik némítja az eredeti hangot.
final class SystemAudioTap {
    private(set) var tapIDs: [AudioObjectID] = []
    private var tapUIDs: [String] = []
    private(set) var aggregateID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?
    private let ioQueue = DispatchQueue(label: "sysau.io", qos: .userInteractive)

    private(set) var sampleRate: Double = 48_000
    var isRunning: Bool { procID != nil }

    /// - Parameter appGroups: külön kevert appok processz-objektumai (appenként egy tap).
    /// - Parameter outputs: kimeneti eszközök; az első a fő (óra), a többi drift-kompenzált.
    func start(appGroups: [[AudioObjectID]], outputs: [OutputDevice], core: RenderCore,
               prepare: (_ sampleRate: Double) throws -> Void) throws {
        stop()
        do {
            let own = AudioProcess.ownObjectID().map { [$0] } ?? []
            let separate = appGroups.flatMap { $0 }
            try makeTap(CATapDescription(stereoGlobalTapButExcludeProcesses: own + separate))
            for group in appGroups.prefix(RenderCore.maxTaps - 1) {
                try makeTap(CATapDescription(stereoMixdownOfProcesses: group))
            }
            let outs = Array(outputs.prefix(RenderCore.maxOutputs))
            try createAggregate(outputUIDs: outs.map(\.uid))
            core.configureOutputs(channelCounts: outs.map { CA.outputChannelCount($0.id) })

            sampleRate = (try? CA.get(aggregateID, kAudioDevicePropertyNominalSampleRate, initial: Float64(0))) ?? 0
            if sampleRate <= 0 { sampleRate = 48_000 }
            try? CA.set(aggregateID, kAudioDevicePropertyBufferFrameSize, value: UInt32(256))

            core.tapCount = tapIDs.count
            try prepare(sampleRate)

            var newProc: AudioDeviceIOProcID?
            try caCheck(AudioDeviceCreateIOProcIDWithBlock(&newProc, aggregateID, ioQueue) { _, inInput, _, outOutput, _ in
                core.process(input: UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: inInput)),
                             output: UnsafeMutableAudioBufferListPointer(outOutput))
            }, "Creating IOProc")
            procID = newProc
            try caCheck(AudioDeviceStart(aggregateID, procID), "Starting aggregate device")
        } catch {
            stop()
            throw error
        }
    }

    func stop() {
        if aggregateID != kAudioObjectUnknown {
            if let procID {
                AudioDeviceStop(aggregateID, procID)
                AudioDeviceDestroyIOProcID(aggregateID, procID)
            }
            AudioHardwareDestroyAggregateDevice(aggregateID)
        }
        procID = nil
        aggregateID = AudioObjectID(kAudioObjectUnknown)
        for id in tapIDs { AudioHardwareDestroyProcessTap(id) }
        tapIDs = []
        tapUIDs = []
    }

    private func makeTap(_ desc: CATapDescription) throws {
        desc.uuid = UUID()
        desc.name = "Conduit tap \(tapIDs.count)"
        desc.isPrivate = true
        desc.muteBehavior = .muted
        var id = AudioObjectID(kAudioObjectUnknown)
        try caCheck(AudioHardwareCreateProcessTap(desc, &id), "Creating process tap")
        tapIDs.append(id)
        tapUIDs.append(desc.uuid.uuidString)
    }

    private func createAggregate(outputUIDs: [String]) throws {
        guard let outputUID = outputUIDs.first else { throw CoreAudioError(status: -1, what: "Selecting output") }
        let subs: [[String: Any]] = outputUIDs.enumerated().map { i, uid in
            i == 0 ? [kAudioSubDeviceUIDKey: uid] : [kAudioSubDeviceUIDKey: uid, kAudioSubDeviceDriftCompensationKey: true]
        }
        let description: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Conduit",
            kAudioAggregateDeviceUIDKey: "hu.ekidio.sysau.aggregate.\(UUID().uuidString)",
            kAudioAggregateDeviceMainSubDeviceKey: outputUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: subs,
            kAudioAggregateDeviceTapListKey: tapUIDs.map {
                [kAudioSubTapDriftCompensationKey: true, kAudioSubTapUIDKey: $0]
            },
        ]
        var id = AudioObjectID(kAudioObjectUnknown)
        try caCheck(AudioHardwareCreateAggregateDevice(description as CFDictionary, &id), "Creating aggregate device")
        aggregateID = id
    }

    deinit { stop() }
}
