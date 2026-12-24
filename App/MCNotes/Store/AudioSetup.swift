import AVFoundation
import Accelerate

/// The audio session, shared by recording and playback.
@MainActor
enum AudioSetup {
    /// How many (the recorder, the playback engine) hold the session active.
    private static var holders = 0

    /// Takes the session for one holder; pair it with `deactivate()`.
    /// Measurement mode switches off the system's voice processing and automatic gain,
    /// which would distort a piano. Output goes to the speaker, or to headphones when connected.
    static func activate() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker, .allowBluetoothA2DP])
        // Without this the system mutes haptics while the microphone is open.
        try session.setAllowHapticsAndSystemSoundsDuringRecording(true)
        try session.setActive(true)
        holders += 1
    }

    /// Gives the session back. When the last holder has done so, other apps are told that their
    /// music or podcast can go on.
    static func deactivate() {
        holders = max(0, holders - 1)
        guard holders == 0 else { return }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// The sound comes out of headphones, so that it does not reach the microphone.
    nonisolated static var headphonesConnected: Bool {
        let ports: Set<AVAudioSession.Port> = [.headphones, .bluetoothA2DP, .bluetoothHFP, .bluetoothLE, .usbAudio]
        return AVAudioSession.sharedInstance().currentRoute.outputs.contains { ports.contains($0.portType) }
    }
}

/// The shape of a recording, for waveforms.
enum RecordingLevels {
    /// The peak (0...1, the loudest stretch is 1) of `count` equal stretches of an audio file.
    /// Empty when the file cannot be read.
    static func load(_ url: URL, count: Int = 240) async -> [Float] {
        await Task.detached(priority: .userInitiated) {
            guard let file = try? AVAudioFile(forReading: url), file.length > 0, count > 0 else { return [] }
            let stretch = AVAudioFrameCount(max(1, file.length / AVAudioFramePosition(count)))
            guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: stretch) else { return [] }
            var peaks: [Float] = []
            while peaks.count < count, (try? file.read(into: buffer, frameCount: stretch)) != nil, buffer.frameLength > 0,
                let samples = buffer.floatChannelData?[0]
            {
                var peak: Float = 0
                vDSP_maxmgv(samples, 1, &peak, vDSP_Length(buffer.frameLength))
                peaks.append(peak)
            }
            let loudest = peaks.max() ?? 0
            return loudest > 0 ? peaks.map { $0 / loudest } : peaks
        }.value
    }
}
