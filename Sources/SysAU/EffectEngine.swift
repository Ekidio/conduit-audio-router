import AVFoundation
import AudioToolbox

/// Egy betöltött Audio Unit effekt a láncban.
final class EffectSlot: ObservableObject, Identifiable {
    let id = UUID()
    let unit: AVAudioUnit
    let name: String
    let manufacturer: String
    let component: AudioComponentDescription

    @Published var bypassed: Bool {
        didSet { unit.auAudioUnit.shouldBypassEffect = bypassed }
    }

    init(unit: AVAudioUnit, name: String, manufacturer: String, bypassed: Bool = false) {
        self.unit = unit
        self.name = name
        self.manufacturer = manufacturer
        self.component = unit.audioComponentDescription
        self.bypassed = bypassed
        unit.auAudioUnit.shouldBypassEffect = bypassed
    }
}

/// Egy sáv a graphban: forrás(tap) → effektek → fader.
struct StripGraph {
    let tap: Int
    let units: [AVAudioNode]
    let fader: AVAudioMixerNode
}

/// Egy AVAudioEngine valós idejű manuális render módban (egy gyűjtősín).
/// Graph: sávok: forrás(tap) → effektek → fader → gyűjtősín → [master effektek] → kimenet.
private final class BusEngine {
    let engine = AVAudioEngine()
    private let bus = AVAudioMixerNode()
    private var ownNodes: [AVAudioNode] = []

    /// 1. fázis: leállítás, a kapcsolatok bontása, a már nem ide tartozó node-ok leválasztása
    /// (egy node egyszerre csak egy engine-é lehet, ezért előbb mindenhonnan le kell választani).
    func prune(keeping keep: [AVAudioNode]) {
        engine.stop()
        for node in ownNodes { engine.disconnectNodeOutput(node) }
        for node in ownNodes where !keep.contains(where: { $0 === node }) { engine.detach(node) }
        ownNodes = ownNodes.filter { n in keep.contains { $0 === n } }
    }

    func nodes(strips: [StripGraph], master: [AVAudioNode], source: (Int) -> AVAudioNode,
               inputs: [AVAudioNode] = []) -> [AVAudioNode] {
        var list: [AVAudioNode] = [bus] + inputs
        for s in strips { list += [source(s.tap)] + s.units + [s.fader] }
        return list + master
    }

    /// 2. fázis: felépítés és indítás; a render blokkot adja vissza.
    func build(sampleRate: Double, strips: [StripGraph], master: [AVAudioNode], inputs: [AVAudioNode] = [],
               source: (Int) -> AVAudioNode) throws -> AVAudioEngineManualRenderingBlock {
        let fmt = MixEngines.format(sampleRate)
        if !engine.isInManualRenderingMode || engine.manualRenderingFormat != fmt {
            try engine.enableManualRenderingMode(.realtime, format: fmt,
                                                 maximumFrameCount: AVAudioFrameCount(RenderCore.maxFrames))
        }
        let newNodes = nodes(strips: strips, master: master, source: source, inputs: inputs)
        for node in newNodes where node.engine == nil { engine.attach(node) }
        ownNodes = newNodes

        for (i, s) in strips.enumerated() {
            var previous: AVAudioNode = source(s.tap)
            for unit in s.units {
                engine.connect(previous, to: unit, format: fmt)
                previous = unit
            }
            engine.connect(previous, to: s.fader, format: fmt)
            engine.connect(s.fader, to: bus, fromBus: 0, toBus: AVAudioNodeBus(i), format: fmt)
        }
        for (j, input) in inputs.enumerated() {
            engine.connect(input, to: bus, fromBus: 0, toBus: AVAudioNodeBus(strips.count + j), format: fmt)
        }
        var previous: AVAudioNode = bus
        for unit in master {
            engine.connect(previous, to: unit, format: fmt)
            previous = unit
        }
        engine.connect(previous, to: engine.mainMixerNode, format: fmt)
        engine.mainMixerNode.outputVolume = 1

        engine.prepare()
        try engine.start()
        return engine.manualRenderingBlock
    }

    func stop() { engine.stop() }
}

/// Egy kimenet terve: a csak oda irányított appok és a kimenet saját AU lánca.
struct OutputPlan {
    var strips: [StripGraph] = []
    var fx: [AVAudioNode] = []
    var isEmpty: Bool { strips.isEmpty && fx.isEmpty }
}

/// A keverő engine-jei: 0 = fő keverék (minden kimenetre, master effektekkel),
/// 1…N = kimenetenként: fő keverék + a csak oda irányított appok → a kimenet AU lánca.
final class MixEngines {
    let core: RenderCore
    private var engines: [BusEngine] = []
    private var sources: [Int: AVAudioSourceNode] = [:]
    /// kimenetenként egy forrás, ami a már kirenderelt fő keveréket adja
    private var mixSources: [AVAudioSourceNode] = []

    private func mixSource(_ d: Int) -> AVAudioSourceNode {
        while mixSources.count <= d {
            let L = core.mixL, R = core.mixR
            mixSources.append(AVAudioSourceNode { _, _, frameCount, ablPtr in
                let abl = UnsafeMutableAudioBufferListPointer(ablPtr)
                let bytes = min(Int(frameCount), RenderCore.maxFrames) * MemoryLayout<Float>.size
                if abl.count > 0, let d = abl[0].mData { memcpy(d, L, bytes) }
                if abl.count > 1, let d = abl[1].mData { memcpy(d, R, bytes) }
                return noErr
            })
        }
        return mixSources[d]
    }

    init(core: RenderCore) {
        self.core = core
    }

    static func format(_ sampleRate: Double) -> AVAudioFormat {
        AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2)!
    }

    /// Elfogad-e az effekt sztereó formátumot (különben a connect ObjC kivételt dobna).
    static func supportsStereo(_ unit: AVAudioUnit, sampleRate: Double) -> Bool {
        let fmt = format(sampleRate)
        let au = unit.auAudioUnit
        guard au.inputBusses.count > 0, au.outputBusses.count > 0 else { return false }
        do {
            try au.inputBusses[0].setFormat(fmt)
            try au.outputBusses[0].setFormat(fmt)
            return true
        } catch {
            return false
        }
    }

    /// engine-enként külön forrás (egy node csak egy engine-é lehet; egy app több kimenetre is szólhat)
    private func source(_ tap: Int, _ engine: Int) -> AVAudioSourceNode {
        let k = tap * 16 + engine
        if let s = sources[k] { return s }
        let L = core.stripL(tap), R = core.stripR(tap)
        let s = AVAudioSourceNode { _, _, frameCount, ablPtr in
            let abl = UnsafeMutableAudioBufferListPointer(ablPtr)
            let bytes = min(Int(frameCount), RenderCore.maxFrames) * MemoryLayout<Float>.size
            if abl.count > 0, let d = abl[0].mData { memcpy(d, L, bytes) }
            if abl.count > 1, let d = abl[1].mData { memcpy(d, R, bytes) }
            return noErr
        }
        sources[k] = s
        return s
    }

    /// (Újra)építi az összes graphot. Közben az IO szál csendet ad ki.
    /// - Parameters:
    ///   - main: a minden kimenetre szóló sávok (→ master AU-k)
    ///   - outputs: kimenetenként a csak oda szóló sávok és a kimenet AU lánca (index = kimenet sorszáma)
    func rebuild(sampleRate: Double, main: [StripGraph], master: [AVAudioNode], outputs: [OutputPlan]) throws {
        core.withRenderLock {
            core.renderBlock = nil
            for d in 0..<RenderCore.maxOutputs { core.busBlocks[d] = nil }
        }
        let outs = Array(outputs.prefix(RenderCore.maxOutputs))
        while engines.count < 1 + outs.count { engines.append(BusEngine()) }

        struct Plan { var strips: [StripGraph]; var master: [AVAudioNode]; var inputs: [AVAudioNode] }
        var plans = [Plan(strips: main, master: master, inputs: [])]
        for (d, o) in outs.enumerated() {
            plans.append(o.isEmpty ? Plan(strips: [], master: [], inputs: []) : Plan(strips: o.strips, master: o.fx, inputs: [mixSource(d)]))
        }
        while plans.count < engines.count { plans.append(Plan(strips: [], master: [], inputs: [])) }

        // 1. fázis: minden engine-ből leválasztjuk, ami máshová kerül
        for (i, (e, plan)) in zip(engines, plans).enumerated() {
            let empty = i > 0 && plan.strips.isEmpty && plan.master.isEmpty
            e.prune(keeping: empty ? [] : e.nodes(strips: plan.strips, master: plan.master,
                                                  source: { self.source($0, i) }, inputs: plan.inputs))
        }
        // 2. fázis: felépítés
        let mainBlock = try engines[0].build(sampleRate: sampleRate, strips: main, master: master, source: { self.source($0, 0) })
        var blocks = [AVAudioEngineManualRenderingBlock?](repeating: nil, count: RenderCore.maxOutputs)
        for d in outs.indices where !outs[d].isEmpty {
            let p = plans[d + 1]
            blocks[d] = try engines[d + 1].build(sampleRate: sampleRate, strips: p.strips, master: p.master,
                                                 inputs: p.inputs, source: { self.source($0, d + 1) })
        }
        core.withRenderLock {
            core.renderBlock = mainBlock
            for d in 0..<RenderCore.maxOutputs { core.busBlocks[d] = blocks[d] }
        }
    }

    func stop() {
        core.withRenderLock {
            core.renderBlock = nil
            for d in 0..<RenderCore.maxOutputs { core.busBlocks[d] = nil }
        }
        engines.forEach { $0.stop() }
    }
}

// MARK: - Elérhető effektek

struct EffectComponent: Identifiable, Hashable {
    let id: String
    let name: String
    let manufacturer: String
    let description: AudioComponentDescription
    let isV3: Bool

    static func == (a: EffectComponent, b: EffectComponent) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }

    static func installed() -> [EffectComponent] {
        let types = [kAudioUnitType_Effect, kAudioUnitType_MusicEffect]
        let comps = types.flatMap { type in
            AVAudioUnitComponentManager.shared().components(matching: AudioComponentDescription(
                componentType: type, componentSubType: 0, componentManufacturer: 0,
                componentFlags: 0, componentFlagsMask: 0))
        }
        var seen = Set<String>()
        return comps.compactMap { c in
            let d = c.audioComponentDescription
            let id = "\(d.componentType)-\(d.componentSubType)-\(d.componentManufacturer)"
            guard seen.insert(id).inserted else { return nil }
            return EffectComponent(id: id, name: c.name, manufacturer: c.manufacturerName, description: d,
                                   isV3: d.componentFlags & AudioComponentFlags.isV3AudioUnit.rawValue != 0)
        }
        .sorted { ($0.manufacturer.lowercased(), $0.name.lowercased()) < ($1.manufacturer.lowercased(), $1.name.lowercased()) }
    }
}
