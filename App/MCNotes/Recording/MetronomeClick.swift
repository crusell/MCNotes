import AVFoundation

/// The metronome as sound, for headphones only: from the speaker it would end up in the recording.
/// One buffer of a beat's length (a short tick, then silence) repeats, so the beat is exact.
@MainActor
final class MetronomeClick {
    private var output: (engine: AVAudioEngine, player: AVAudioPlayerNode, format: AVAudioFormat)?

    /// Ticks every `interval` seconds, starting now. Nil is silence.
    func set(interval: TimeInterval?) {
        output?.player.stop()
        guard let interval else {
            output?.engine.stop()
            return
        }
        let (engine, player, format) = output ?? makeOutput()
        let length = AVAudioFrameCount(interval * format.sampleRate)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: length), let samples = buffer.floatChannelData?[0]
        else { return }
        buffer.frameLength = length
        for frame in 0..<Int(length) {
            // 30 ms of a fading 1 kHz tone.
            let time = Double(frame) / format.sampleRate
            samples[frame] = time < 0.03 ? Float(0.5 * sin(2 * .pi * 1000 * time) * exp(-time / 0.005)) : 0
        }
        guard engine.isRunning || (try? engine.start()) != nil else { return }
        player.scheduleBuffer(buffer, at: nil, options: .loops)
        player.play()
    }

    private func makeOutput() -> (AVAudioEngine, AVAudioPlayerNode, AVAudioFormat) {
        let engine = AVAudioEngine()
        let player = AVAudioPlayerNode()
        // 44.1 kHz mono is always available.
        let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        output = (engine, player, format)
        return (engine, player, format)
    }
}
