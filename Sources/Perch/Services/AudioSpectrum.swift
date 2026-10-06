import AppKit
import CoreAudio
import AudioToolbox
import Accelerate

/// A real spectrum of what the Mac is playing, for the visualizer. Uses a Core Audio
/// process tap (macOS 14.4+) on the system output — the user is asked once for
/// "audio capture" permission. Nothing is recorded: each buffer becomes a handful of
/// band levels and is thrown away. Runs only while music plays and a visualizer is wanted.
final class AudioSpectrum {
    static let shared = AudioSpectrum()

    static let bandCount = 24
    /// Called on the main queue, ~30 times a second, with 0…1 levels low → high.
    var onBands: ([Double]) -> Void = { _ in }
    private(set) var isRunning = false
    /// Set when the tap couldn't be made (older macOS, or permission refused).
    private(set) var unavailable = false

    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var aggregateID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?
    private let queue = DispatchQueue(label: "perch.spectrum", qos: .userInteractive)

    // Analysis state (touched only on `queue`).
    private let fftSize = 1024
    private var window: [Float] = []
    private var ring: [Float] = []
    private var smoothed: [Float] = Array(repeating: 0, count: AudioSpectrum.bandCount)
    private var fft: vDSP.FFT<DSPSplitComplex>?
    private var lastEmit = Date.distantPast
    private var runningPeak: Float = 0.5
    private var bandEdges: [Int] = []

    func start() {
        guard !isRunning, !unavailable else { return }
        guard #available(macOS 14.4, *) else { unavailable = true; return }
        if !makeTap() { teardown(); unavailable = true; return }
        isRunning = true
    }

    func stop() {
        guard isRunning else { return }
        teardown()
        isRunning = false
        DispatchQueue.main.async { self.onBands(Array(repeating: 0, count: Self.bandCount)) }
    }

    // MARK: tap

    @available(macOS 14.4, *)
    private func makeTap() -> Bool {
        prepareAnalysis()
        // Everything the Mac plays, except Perch itself.
        let me = Self.processObject(for: getpid())
        let desc = CATapDescription(stereoGlobalTapButExcludeProcesses: me.map { [$0] } ?? [])
        desc.uuid = UUID()
        desc.muteBehavior = .unmuted
        desc.isPrivate = true
        desc.name = "\(Brand.name) visualizer"
        guard AudioHardwareCreateProcessTap(desc, &tapID) == noErr, tapID != kAudioObjectUnknown else { return false }

        guard let outputUID = Self.defaultOutputUID() else { return false }
        let aggregate: [String: Any] = [
            kAudioAggregateDeviceNameKey: "\(Brand.name) Visualizer",
            kAudioAggregateDeviceUIDKey: "app.perch.visualizer.\(UUID().uuidString)",
            kAudioAggregateDeviceMainSubDeviceKey: outputUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outputUID]],
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapDriftCompensationKey: true,
                                               kAudioSubTapUIDKey: desc.uuid.uuidString]],
        ]
        guard AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &aggregateID) == noErr else { return false }

        let status = AudioDeviceCreateIOProcIDWithBlock(&procID, aggregateID, queue) { [weak self] _, input, _, _, _ in
            self?.consume(input)
        }
        guard status == noErr, let procID else { return false }
        return AudioDeviceStart(aggregateID, procID) == noErr
    }

    private func teardown() {
        if let procID, aggregateID != kAudioObjectUnknown {
            AudioDeviceStop(aggregateID, procID)
            AudioDeviceDestroyIOProcID(aggregateID, procID)
        }
        procID = nil
        if aggregateID != kAudioObjectUnknown { AudioHardwareDestroyAggregateDevice(aggregateID) }
        aggregateID = kAudioObjectUnknown
        if #available(macOS 14.4, *), tapID != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tapID) }
        tapID = kAudioObjectUnknown
    }

    // MARK: analysis

    private func prepareAnalysis() {
        window = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized, count: fftSize, isHalfWindow: false)
        ring = []
        fft = vDSP.FFT(log2n: vDSP_Length(log2(Double(fftSize))), radix: .radix2, ofType: DSPSplitComplex.self)
        // Log-spaced bands from ~40 Hz to ~16 kHz (at 48 kHz, bin width ≈ 47 Hz).
        let bins = fftSize / 2
        let lo = log2(1.0), hi = log2(Double(bins - 1))
        bandEdges = (0...Self.bandCount).map { i in
            Int(pow(2, lo + (hi - lo) * Double(i) / Double(Self.bandCount)).rounded())
        }
        for i in 1..<bandEdges.count where bandEdges[i] <= bandEdges[i - 1] { bandEdges[i] = bandEdges[i - 1] + 1 }
    }

    private func consume(_ list: UnsafePointer<AudioBufferList>) {
        let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: list))
        guard let first = buffers.first, let data = first.mData else { return }
        let channels = max(Int(first.mNumberChannels), 1)
        let frames = Int(first.mDataByteSize) / (MemoryLayout<Float>.size * channels)
        let samples = data.assumingMemoryBound(to: Float.self)
        // Interleaved stereo → mono.
        for f in 0..<frames {
            var sum: Float = 0
            for c in 0..<channels { sum += samples[f * channels + c] }
            ring.append(sum / Float(channels))
        }
        guard ring.count >= fftSize else { return }
        let frame = Array(ring.suffix(fftSize))
        ring.removeFirst(ring.count - fftSize / 2)   // 50% overlap
        analyse(frame)
    }

    private func analyse(_ frame: [Float]) {
        guard let fft else { return }
        let n = fftSize / 2
        var windowed = vDSP.multiply(frame, window)
        var real = [Float](repeating: 0, count: n), imag = [Float](repeating: 0, count: n)
        var magnitudes = [Float](repeating: 0, count: n)
        real.withUnsafeMutableBufferPointer { rp in
            imag.withUnsafeMutableBufferPointer { ip in
                var split = DSPSplitComplex(realp: rp.baseAddress!, imagp: ip.baseAddress!)
                windowed.withUnsafeMutableBytes { raw in
                    raw.bindMemory(to: DSPComplex.self).baseAddress.map { vDSP_ctoz($0, 2, &split, 1, vDSP_Length(n)) }
                }
                fft.forward(input: split, output: &split)
                vDSP.absolute(split, result: &magnitudes)
            }
        }
        _ = windowed
        var bands = [Float](repeating: 0, count: Self.bandCount)
        for b in 0..<Self.bandCount {
            let a = min(bandEdges[b], n - 1), z = min(max(bandEdges[b + 1], a + 1), n)
            let peak = magnitudes[a..<z].max() ?? 0
            // dB, mapped from about -60…0 to 0…1, with a gentle tilt so highs aren't starved.
            let db = 20 * log10(max(peak / Float(fftSize / 4), 1e-6))
            let tilt = Float(b) / Float(Self.bandCount) * 9
            bands[b] = min(max((db + tilt + 70) / 70, 0), 1)
        }
        // Automatic gain: follow the loudest recent frame, so a quiet acoustic track and
        // a loud master both use the full height — then expand, so beats punch and
        // quiet passages fall away instead of every bar sitting near the top.
        let loudest = bands.max() ?? 0
        runningPeak = max(loudest, runningPeak * 0.996, 0.25)
        for b in 0..<bands.count {
            bands[b] = pow(min(bands[b] / runningPeak, 1), 2.6)
        }
        // Fast attack, slow release — how good meters move.
        for b in 0..<bands.count {
            smoothed[b] = bands[b] > smoothed[b] ? smoothed[b] * 0.35 + bands[b] * 0.65 : smoothed[b] * 0.82 + bands[b] * 0.18
        }
        let now = Date()
        guard now.timeIntervalSince(lastEmit) > 1.0 / 40 else { return }
        lastEmit = now
        let out = smoothed.map(Double.init)
        DispatchQueue.main.async { self.onBands(out) }
    }

    // MARK: Core Audio lookups

    private static func defaultOutputUID() -> String? {
        var device = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device) == noErr else { return nil }
        var uid: Unmanaged<CFString>?
        size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        address.mSelector = kAudioDevicePropertyDeviceUID
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &uid) == noErr, let uid else { return nil }
        return uid.takeRetainedValue() as String
    }

    private static func processObject(for pid: pid_t) -> AudioObjectID? {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyTranslatePIDToProcessObject,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var pidValue = pid
        var object = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address,
                                                UInt32(MemoryLayout<pid_t>.size), &pidValue, &size, &object)
        return status == noErr && object != kAudioObjectUnknown ? object : nil
    }
}

/// What the visualizer bars draw. Kept apart from the media model on purpose: only the
/// bars on screen observe it, so 40 updates a second redraw a few capsules — not the
/// whole island. The audio tap (or the stand-in motion) runs only while a visualizer
/// is actually visible and music is playing.
final class AudioLevels: ObservableObject {
    static let shared = AudioLevels()

    @Published private(set) var bands: [Double] = []
    @Published private(set) var isLive = false

    /// Set by MediaController.
    var playing = false { didSet { if playing != oldValue { update() } } }
    /// Each track gets its own tempo and pattern in Rhythm mode (set on track change).
    var trackSeed: String = "" { didSet { if trackSeed != oldValue { reseed() } } }
    private var bpm: Double = 112
    private var bandPhase: [Double] = []
    private var started = Date()

    private var viewers = 0
    private var standIn: Timer?
    private var lastSignal = Date.distantPast
    private var phase: Double = 0

    init() {
        AudioSpectrum.shared.onBands = { [weak self] bands in
            guard let self, AudioSpectrum.shared.isRunning else { return }
            // Silence while "playing" (no permission yet, a muted stream): let the
            // stand-in motion carry on rather than freezing the bars flat.
            if (bands.max() ?? 0) > 0.04 { self.lastSignal = Date() }
            let live = Date().timeIntervalSince(self.lastSignal) < 2.5
            if live { self.bands = bands }
            if live != self.isLive { self.isLive = live }
        }
    }

    func attach() { viewers += 1; update() }
    func detach() { viewers = max(viewers - 1, 0); update() }

    /// Starts or stops the tap and the stand-in to match what's on screen.
    func update() {
        let prefs = Preferences.shared
        let active = viewers > 0 && playing && prefs.showVisualizer
        if active && prefs.liveVisualizer {
            AudioSpectrum.shared.start()
        } else if AudioSpectrum.shared.isRunning {
            AudioSpectrum.shared.stop()
            isLive = false
        }
        if active, standIn == nil {
            let t = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in self?.tick() }
            t.tolerance = 0.005
            RunLoop.main.add(t, forMode: .common)
            standIn = t
        } else if !active {
            standIn?.invalidate()
            standIn = nil
            if !bands.isEmpty { bands = [] }
        }
    }

    /// Rhythm mode — no permission, no audio: a beat-locked pattern that reads like
    /// music. Each track gets a tempo (88–132 BPM) and its own groove from its title;
    /// the low bands pulse with a kick that decays, the mids answer on the backbeat,
    /// the highs shimmer on the off-beats, and everything breathes a little.
    private func reseed() {
        var h: UInt64 = 1469598103934665603
        for b in trackSeed.utf8 { h = (h ^ UInt64(b)) &* 1099511628211 }
        bpm = 88 + Double(h % 45)
        bandPhase = (0..<AudioSpectrum.bandCount).map { i in Double((h >> UInt64(i % 48)) & 0xFF) / 255 * .pi * 2 }
        started = Date()
    }

    private func tick() {
        guard !isLive else { return }
        if bandPhase.isEmpty { reseed() }
        let t = Date().timeIntervalSince(started)
        let beat = t * bpm / 60
        let inBeat = beat - floor(beat)
        // Envelopes that decay slowly enough to read: a kick on every beat, a snare on
        // 2 and 4, hats on the eighths.
        let kick = exp(-inBeat * 3.2)
        let snare = Int(floor(beat)) % 2 == 1 ? exp(-inBeat * 4) : 0
        let half = beat * 2 - floor(beat * 2)
        let hat = exp(-half * 6)
        let count = AudioSpectrum.bandCount
        bands = (0..<count).map { i in
            let x = Double(i) / Double(count - 1)
            // Where each instrument lives in the spectrum.
            let low = max(0, 1 - x * 2.6), mid = max(0, 1 - abs(x - 0.45) * 2.6), high = max(0, (x - 0.5) * 2)
            let melody = 0.5 + 0.5 * sin(t * (1.3 + x * 2.1) + bandPhase[i])   // a line that wanders
            let v = 0.18 + 0.82 * low * kick + 0.6 * mid * max(snare, 0.35 * melody) + 0.5 * high * hat * (0.5 + 0.5 * melody)
                + 0.22 * melody
            return min(1, max(0.08, v))
        }
    }
}
