import AVFoundation
import MCNotesCore
import Observation
import UIKit

/// Plays a piece on the piano and its recording, together, from one audio engine:
/// the recording through a player, the piece through a sampler, both into the mixer.
///
/// Make one for the whole app and pass it through the environment: every engine holds its own
/// copy of the 88 piano samples.
@MainActor
@Observable
final class PlaybackEngine {
    /// Playing keeps the screen awake: the score is read, not touched.
    private(set) var isPlaying = false {
        didSet { UIApplication.shared.isIdleTimerDisabled = isPlaying }
    }
    /// The piano samples are loaded. Before that `play()` waits for them and `sound(pitch:)` is silent.
    private(set) var isReady = false
    /// Set when the piano samples could not be loaded: the piano stays silent.
    private(set) var failure: String?
    /// The clock: where the playback is, in grid units (sixteenths) from the start of the piece.
    private(set) var positionUnits: Double = 0
    /// Where the playback ends: the piece or the recording, whichever is longer.
    private(set) var lengthUnits: Double = 0
    /// 0 is the recording alone, 1 the score alone. In the middle both are at full level.
    var balance: Double = 1 {
        didSet { applyBalance() }
    }
    /// Speed, 1 is as written. The pitch stays.
    var rate: Double = 1 {
        willSet { anchorClock() }
        didSet { applyRate() }
    }
    /// Grid units to repeat. Nil plays to the end and stops.
    var loop: Range<Int>?
    /// Seconds of the recording before the start of the piece: the recording plays from there. Set by `load`.
    @ObservationIgnored private var recordingOffset: TimeInterval = 0

    @ObservationIgnored private let engine = AVAudioEngine()
    @ObservationIgnored private let sampler = AVAudioUnitSampler()
    @ObservationIgnored private let player = AVAudioPlayerNode()
    @ObservationIgnored private let timePitch = AVAudioUnitTimePitch()
    @ObservationIgnored private let recordingMixer = AVAudioMixerNode()
    /// One for the life of the engine: when a sequencer goes away, the next one made for the same
    /// engine no longer reaches the sampler.
    @ObservationIgnored private lazy var sequencer = AVAudioSequencer(audioEngine: engine)
    @ObservationIgnored private var file: AVAudioFile?
    /// The recording that was asked for, also when it could not be opened.
    @ObservationIgnored private var recordingURL: URL?
    @ObservationIgnored private var samples: Task<Void, Never>?
    /// `play()` was called before the samples were loaded.
    @ObservationIgnored private var playsWhenReady = false
    /// This engine holds the audio session active.
    @ObservationIgnored private var holdsSession = false
    /// Grid units per second at rate 1.
    @ObservationIgnored private var unitsPerSecond = 8.0
    /// The length of the piece alone, in grid units.
    @ObservationIgnored private var pieceUnits = 0.0
    /// While playing: a position and the moment it was reached. The clock runs on from there.
    @ObservationIgnored private var anchor: (units: Double, time: TimeInterval)?
    @ObservationIgnored private var clock: Task<Void, Never>?
    @ObservationIgnored private var preview: (key: UInt8, end: Task<Void, Never>)?

    init() {
        for node in [sampler, player, timePitch, recordingMixer] { engine.attach(node) }
        engine.connect(sampler, to: engine.mainMixerNode, format: nil)
        engine.connect(recordingMixer, to: engine.mainMixerNode, format: nil)
        // The samples are quiet.
        sampler.overallGain = 12
        applyBalance()
        // One file per key; the sampler maps each to the note in its name. Loading takes a moment,
        // and until it is done nothing else touches the sampler's notes.
        let keys = Self.pianoFiles
        samples = Task { [weak self, sampler] in
            let problem = await Task.detached(priority: .userInitiated) { () -> String? in
                guard !keys.isEmpty else { return String(localized: "The piano sound is missing from the app.") }
                do {
                    try sampler.loadAudioFiles(at: keys)
                    return nil
                } catch {
                    return String(localized: "The piano sound could not be loaded. \(error.localizedDescription)")
                }
            }.value
            guard let self, !Task.isCancelled else { return }
            self.failure = problem
            self.isReady = problem == nil
            if self.isReady, self.playsWhenReady { self.play() }
            self.playsWhenReady = false
        }
    }

    isolated deinit {
        samples?.cancel()
        stop()
    }

    /// Sets what to play. The position is kept when the recording is the same (the piece was edited),
    /// otherwise it returns to the start. `offset` is where the piece starts in the recording, in
    /// seconds: Compare lines the two up, the score and the editor play the piece alone.
    func load(piece: Piece, recording: URL?, offset: TimeInterval = 0) {
        pause()
        if recording != recordingURL {
            recordingURL = recording
            engine.stop()
            engine.disconnectNodeOutput(player)
            engine.disconnectNodeOutput(timePitch)
            file = recording.flatMap { try? AVAudioFile(forReading: $0) }
            if let file {
                engine.connect(player, to: timePitch, format: file.processingFormat)
                engine.connect(timePitch, to: recordingMixer, format: file.processingFormat)
            }
            positionUnits = 0
        }
        recordingOffset = offset
        unitsPerSecond = piece.unitsPerSecond
        pieceUnits = Double(piece.barCount * piece.unitsPerBar)
        updateLength()

        // Loading replaces what the sequencer held.
        try? sequencer.load(from: piece.midi(), options: [])
        for track in sequencer.tracks { track.destinationAudioUnit = sampler }
    }

    private func updateLength() {
        let recorded = file.map { (Double($0.length) / $0.fileFormat.sampleRate - recordingOffset) * unitsPerSecond } ?? 0
        lengthUnits = max(pieceUnits, recorded)
        if !isPlaying { positionUnits = min(positionUnits, lengthUnits) }
    }

    /// Starts at once, or as soon as the piano samples are loaded.
    func play() {
        guard isReady else {
            playsWhenReady = failure == nil
            return
        }
        guard !isPlaying, lengthUnits > 0, startEngine() else { return }
        let range = playRange
        if positionUnits >= range.upperBound - 0.01 || positionUnits < range.lowerBound {
            positionUnits = range.lowerBound
        }
        startSources()
        isPlaying = true
        clock = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(16))
                guard let self, !Task.isCancelled else { return }
                self.tick()
            }
        }
    }

    func pause() {
        playsWhenReady = false
        guard isPlaying else { return }
        positionUnits = min(currentUnits, lengthUnits)
        stopSources()
        clock?.cancel()
        clock = nil
        isPlaying = false
    }

    func seek(toUnit unit: Double) {
        positionUnits = min(max(unit, 0), lengthUnits)
        if isPlaying {
            stopSources()
            startSources()
        }
    }

    /// To the bar before (-1) or after (1). Back from inside a bar goes to its start, and from its
    /// start (within a sixteenth) to the bar before.
    func stepBar(_ direction: Int, unitsPerBar: Int) {
        let bar = Double(unitsPerBar)
        let from = direction < 0 ? positionUnits - 1 : positionUnits + bar
        seek(toUnit: (from / bar).rounded(.down) * bar)
    }

    /// A short note, for the editor: what the pitch just set sounds like.
    func sound(pitch: Int) {
        guard isReady, Piece.pitchRange.contains(pitch), startEngine() else { return }
        endPreview()
        let key = UInt8(pitch)
        sampler.startNote(key, withVelocity: 90, onChannel: 0)
        preview = (
            key,
            Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(400))
                if !Task.isCancelled { self?.endPreview() }
            }
        )
    }

    /// Ends all sound and stops the engine. Call when the screen that plays goes away.
    func stop() {
        pause()
        endPreview()
        engine.stop()
        if holdsSession {
            holdsSession = false
            AudioSetup.deactivate()
        }
    }

    // MARK: Clock

    /// The loop, or the whole length.
    private var playRange: Range<Double> {
        guard let loop, !loop.isEmpty, Double(loop.lowerBound) < lengthUnits else { return 0..<lengthUnits }
        return Double(max(loop.lowerBound, 0))..<min(Double(loop.upperBound), lengthUnits)
    }

    private var currentUnits: Double {
        guard let anchor else { return positionUnits }
        return anchor.units + (ProcessInfo.processInfo.systemUptime - anchor.time) * speed * unitsPerSecond
    }

    /// Before the rate changes: the clock continues from here at the new rate.
    private func anchorClock() {
        guard isPlaying else { return }
        positionUnits = currentUnits
        anchor = (positionUnits, ProcessInfo.processInfo.systemUptime)
    }

    private func tick() {
        guard isPlaying else { return }
        // A route change or an interruption stops the engine.
        guard engine.isRunning else {
            pause()
            return
        }
        let range = playRange
        let units = currentUnits
        if units < range.upperBound {
            positionUnits = units
        } else if loop != nil {
            seek(toUnit: range.lowerBound)
        } else {
            pause()
        }
    }

    // MARK: Sound

    private func startEngine() -> Bool {
        if engine.isRunning { return true }
        do {
            if !holdsSession {
                try AudioSetup.activate()
                holdsSession = true
            }
            // The sampler forgets its samples when the engine stops, and plays a plain tone instead.
            try sampler.loadAudioFiles(at: Self.pianoFiles)
            try engine.start()
            return true
        } catch {
            return false
        }
    }

    /// Starts the piece and the recording at `positionUnits`.
    private func startSources() {
        sequencer.currentPositionInBeats = positionUnits / 4
        sequencer.rate = Float(speed)
        sequencer.prepareToPlay()
        try? sequencer.start()
        if let file {
            let frame = AVAudioFramePosition(
                (positionUnits / unitsPerSecond + recordingOffset) * file.processingFormat.sampleRate)
            if frame >= 0, frame < file.length {
                player.scheduleSegment(file, startingFrame: frame, frameCount: AVAudioFrameCount(file.length - frame), at: nil)
                player.play()
            }
        }
        anchor = (positionUnits, ProcessInfo.processInfo.systemUptime)
    }

    private func stopSources() {
        sequencer.stop()
        player.stop()
        // The sequencer leaves the notes it has started sounding.
        for key in Piece.pitchRange { sampler.stopNote(UInt8(key), onChannel: 0) }
        anchor = nil
    }

    private func endPreview() {
        guard let preview else { return }
        preview.end.cancel()
        sampler.stopNote(preview.key, onChannel: 0)
        self.preview = nil
    }

    private func applyBalance() {
        let balance = min(max(balance, 0), 1)
        recordingMixer.outputVolume = Float(min(1, 2 * (1 - balance)))
        sampler.volume = Float(min(1, 2 * balance))
    }

    private func applyRate() {
        timePitch.rate = Float(speed)
        sequencer.rate = Float(speed)
    }

    /// The rate, within what sounds like a piano.
    private var speed: Double { min(max(rate, 0.25), 2) }

    /// The 88 bundled piano samples (`piano-C4.m4a`, ...).
    private static var pianoFiles: [URL] {
        (Bundle.main.urls(forResourcesWithExtension: "m4a", subdirectory: nil) ?? [])
            .filter { $0.lastPathComponent.hasPrefix("piano-") }
    }
}
