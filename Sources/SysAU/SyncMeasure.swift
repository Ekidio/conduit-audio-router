import Accelerate
import AVFoundation
import Foundation

/// Mért szinkron: a kimenetek sorban egy-egy rövid zajlöketet adnak (RenderCore.testAt), a mikrofon felveszi,
/// és a beérkezések időkülönbségéből megkapjuk az eszközök egymáshoz mért késését.
enum SyncMeasure {
    struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ s: String) { errorDescription = s }
    }

    /// Két teszt-hang között eltelt idő
    static let spacing = 1.3
    /// A leghosszabb várt késés: minden kimenet hangját csak a saját időablakában keressük
    /// [kibocsátás − 0,15 s, kibocsátás + maxLatency], így a közeli, hangos eszköz nem zavarhatja a távolit.
    static let maxLatency = 1.0
    static let lead = 0.2

    /// - Returns: kimenetenkénti késés ms-ban, az első kimenethez (0) viszonyítva
    static func run(core: RenderCore, outputs: Int, sampleRate: Double) async throws -> [Double] {
        guard await AVCaptureDevice.requestAccess(for: .audio) else {
            throw Failure("Measuring needs microphone access (System Settings → Privacy & Security → Microphone).")
        }
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let fmt = input.outputFormat(forBus: 0)
        guard fmt.sampleRate > 0, fmt.channelCount > 0 else { throw Failure("No microphone available.") }
        let micRate = fmt.sampleRate

        final class Collector: @unchecked Sendable {
            let lock = NSLock()
            var samples: [Float] = []
        }
        let rec = Collector()
        rec.samples.reserveCapacity(Int(micRate * (Double(outputs) * spacing + 3)))
        input.installTap(onBus: 0, bufferSize: 1024, format: fmt) { buf, _ in
            guard let ch = buf.floatChannelData?[0] else { return }
            let n = Int(buf.frameLength)
            rec.lock.lock()
            rec.samples.append(contentsOf: UnsafeBufferPointer(start: ch, count: n))
            rec.lock.unlock()
        }
        try engine.start()
        core.testMute = true
        defer {
            input.removeTap(onBus: 0)
            engine.stop()
            for d in 0..<RenderCore.maxOutputs { core.testAt[d] = -1 }
            core.testMute = false
        }

        // a műsor elhalkul (a késleltetők kiürülnek), aztán a teszt-hangok sorban
        try await Task.sleep(for: .milliseconds(400))
        rec.lock.lock()
        let armIndex = rec.samples.count       // a kibocsátás nullpontja a felvételben (± puffernyi)
        rec.lock.unlock()
        let start = core.sampleClock + Int64(lead * sampleRate)
        for d in 0..<outputs {
            core.testAt[d] = start + Int64(Double(d) * spacing * sampleRate)
        }
        try await Task.sleep(for: .seconds(lead + Double(outputs - 1) * spacing + maxLatency + 0.4))

        rec.lock.lock()
        let x = rec.samples
        rec.lock.unlock()
        let templates = (0..<outputs).map { Array(UnsafeBufferPointer(start: core.burst($0), count: RenderCore.burstLen)) }
        return try analyze(x, micRate: micRate, templates: templates, templateRate: sampleRate, armIndex: armIndex)
    }

    /// Mindegyik kimenet saját zajmintáját keressük a felvételben (keresztkorreláció);
    /// a csúcsok helyéből és a kibocsátás ismert különbségeiből adódik a relatív késés.
    static func analyze(_ x: [Float], micRate: Double, templates: [[Float]], templateRate: Double,
                        armIndex: Int) throws -> [Double] {
        var peaks: [Int] = []
        for (d, t0) in templates.enumerated() {
            let t = resample(t0, from: templateRate, to: micRate)
            let m = t.count
            guard x.count > m * 4 else { throw Failure("Recording too short.") }
            // a kimenet saját időablaka a felvételben
            let fire = armIndex + Int((lead + Double(d) * spacing) * micRate)
            let lo = max(fire - Int(0.15 * micRate), 0)
            let hi = min(fire + Int(maxLatency * micRate) + m, x.count)
            guard hi - lo > m * 2 else { throw Failure("Recording too short.") }
            let seg = Array(x[lo..<hi])
            let n = seg.count - m + 1
            var corr = [Float](repeating: 0, count: n)
            vDSP_conv(seg, 1, t, 1, &corr, 1, vDSP_Length(n), vDSP_Length(m))
            var absCorr = [Float](repeating: 0, count: n)
            vDSP_vabs(corr, 1, &absCorr, 1, vDSP_Length(n))
            var peak: Float = 0
            var idx: vDSP_Length = 0
            vDSP_maxvi(absCorr, 1, &peak, &idx, vDSP_Length(n))
            var rms: Float = 0
            vDSP_rmsqv(absCorr, 1, &rms, vDSP_Length(n))
            let at = lo + Int(idx)
            dlog("Mért szinkron: \(d + 1). kimenet csúcs \(String(format: "%.1f", peak / max(rms, 1e-12)))× az átlag fölött, " +
                 "kibocsátás után \(Int(Double(at - fire) / micRate * 1000)) ms")
            guard peak > rms * 6 else {
                throw Failure("Could not hear output \(d + 1) clearly enough. Turn it up or move it closer to the Mac, then try again.")
            }
            peaks.append(at)
        }
        return peaks.enumerated().map { d, p in
            (Double(p - peaks[0]) / micRate - Double(d) * spacing) * 1000
        }
    }

    private static func resample(_ t: [Float], from: Double, to: Double) -> [Float] {
        guard abs(from - to) > 1 else { return t }
        let n = Int(Double(t.count) * to / from)
        return (0..<n).map { i in
            let pos = Double(i) * from / to
            let j = Int(pos), f = Float(pos - Double(j))
            return j + 1 < t.count ? t[j] * (1 - f) + t[j + 1] * f : t[min(j, t.count - 1)]
        }
    }
}
