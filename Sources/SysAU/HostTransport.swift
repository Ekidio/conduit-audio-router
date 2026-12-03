import AudioToolbox
import AVFoundation

/// A SysAU „hostként” mindig lejátszásban van (élő rendszerhang): a pluginok, amelyek a host transportját
/// kérdezik (pl. a mérők álló transportnál nem mérnek), így futó lejátszást látnak.
/// A visszahívások a render-szálon futnak: csak az órát olvassák, nem foglalnak memóriát.
enum HostTransport {
    private static let tickToSec: Double = {
        var tb = mach_timebase_info_data_t()
        mach_timebase_info(&tb)
        return Double(tb.numer) / Double(tb.denom) / 1e9
    }()
    nonisolated(unsafe) private static var ticksToSec: Double = 0
    private static let t0 = mach_absolute_time()
    private static let tempo: Float64 = 120

    @inline(__always) private static func seconds() -> Double {
        Double(mach_absolute_time() &- t0) * ticksToSec
    }

    /// A host-visszahívások beállítása egy AU-n (v2 tulajdonság; a v3 burkolók is továbbadják).
    static func install(on unit: AVAudioUnit) {
        ticksToSec = tickToSec
        var info = HostCallbackInfo(
            hostUserData: nil,
            beatAndTempoProc: { _, beat, tempo in
                beat?.pointee = HostTransport.seconds() * HostTransport.tempo / 60
                tempo?.pointee = HostTransport.tempo
                return noErr
            },
            musicalTimeLocationProc: { _, offset, num, denom, downbeat in
                let beats = HostTransport.seconds() * HostTransport.tempo / 60
                offset?.pointee = 0
                num?.pointee = 4
                denom?.pointee = 4
                downbeat?.pointee = (beats / 4).rounded(.down) * 4
                return noErr
            },
            transportStateProc: { _, playing, changed, sample, cycling, cs, ce in
                playing?.pointee = true
                changed?.pointee = false
                sample?.pointee = HostTransport.seconds() * 48_000
                cycling?.pointee = false
                cs?.pointee = 0; ce?.pointee = 0
                return noErr
            },
            transportStateProc2: { _, playing, recording, changed, sample, cycling, cs, ce in
                playing?.pointee = true
                recording?.pointee = false
                changed?.pointee = false
                sample?.pointee = HostTransport.seconds() * 48_000
                cycling?.pointee = false
                cs?.pointee = 0; ce?.pointee = 0
                return noErr
            })
        let st = AudioUnitSetProperty(unit.audioUnit, kAudioUnitProperty_HostCallbacks, kAudioUnitScope_Global, 0,
                                      &info, UInt32(MemoryLayout<HostCallbackInfo>.size))
        if st != noErr { dlog("Host transport nem állítható (\(st))") }
        // v3 pluginoknak blokkokkal is
        let au = unit.auAudioUnit
        if au.transportStateBlock == nil {
            au.transportStateBlock = { flags, sample, cs, ce in
                flags?.pointee = [.moving]
                sample?.pointee = HostTransport.seconds() * 48_000
                cs?.pointee = 0; ce?.pointee = 0
                return true
            }
        }
        if au.musicalContextBlock == nil {
            au.musicalContextBlock = { tempo, num, denom, beat, offset, downbeat in
                let b = HostTransport.seconds() * HostTransport.tempo / 60
                tempo?.pointee = HostTransport.tempo
                num?.pointee = 4; denom?.pointee = 4
                beat?.pointee = b
                offset?.pointee = 0
                downbeat?.pointee = (b / 4).rounded(.down) * 4
                return true
            }
        }
    }
}
