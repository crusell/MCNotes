import AVFoundation
import Observation

enum AudioSession {
    /// One setup for recording and playback. Measurement mode switches off the system's
    /// voice processing and automatic gain, which would distort a piano.
    static func activate() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker])
        try session.setActive(true)
    }
}

/// Plays either the original recording or the transcribed notes.
@Observable
final class Playback {
    enum Source { case recording, notes }
    private(set) var playing: Source?

    private var player: AVAudioPlayer?
    private var sequencer: AVAudioSequencer?
    private var finish: Task<Void, Never>?

    // Built on first use. No sound bank is loaded, so the sampler plays a plain test tone.
    @ObservationIgnored private lazy var synth: (engine: AVAudioEngine, sampler: AVAudioUnitSampler) = {
        let engine = AVAudioEngine()
        let sampler = AVAudioUnitSampler()
        engine.attach(sampler)
        engine.connect(sampler, to: engine.mainMixerNode, format: nil)
        return (engine, sampler)
    }()

    func stop() {
        finish?.cancel()
        player?.stop()
        if let sequencer {
            sequencer.stop()
            synth.engine.stop()
        }
        sequencer = nil
        playing = nil
    }

    func play(recording url: URL) throws {
        stop()
        try AudioSession.activate()
        let player = try AVAudioPlayer(contentsOf: url)
        player.play()
        self.player = player
        finish(after: player.duration, source: .recording)
    }

    func play(midiFile url: URL, duration: Double) throws {
        stop()
        try AudioSession.activate()
        try synth.engine.start()
        let sequencer = AVAudioSequencer(audioEngine: synth.engine)
        try sequencer.load(from: url)
        sequencer.tracks.forEach { $0.destinationAudioUnit = synth.sampler }
        sequencer.prepareToPlay()
        try sequencer.start()
        self.sequencer = sequencer
        finish(after: duration + 0.5, source: .notes)
    }

    private func finish(after seconds: Double, source: Source) {
        playing = source
        finish = Task { @MainActor in
            try? await Task.sleep(for: .seconds(seconds))
            if !Task.isCancelled { stop() }
        }
    }
}
