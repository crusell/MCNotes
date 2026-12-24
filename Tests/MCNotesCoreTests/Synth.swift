import AVFoundation

struct PlayedNote {
    var pitch: UInt8
    var start: Double
    var duration: Double
}

/// Renders notes with the piano of the built-in macOS General MIDI sound bank into an audio file.
func renderPiano(_ notes: [PlayedNote], to url: URL) throws {
    let engine = AVAudioEngine()
    let sampler = AVAudioUnitSampler()
    let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!
    engine.attach(sampler)
    engine.connect(sampler, to: engine.mainMixerNode, format: format)
    try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 512)
    try engine.start()
    try sampler.loadSoundBankInstrument(
        at: URL(fileURLWithPath: "/System/Library/Components/CoreAudio.component/Contents/Resources/gs_instruments.dls"),
        program: 0, bankMSB: UInt8(kAUSampler_DefaultMelodicBankMSB), bankLSB: 0)

    var events: [(time: Double, on: Bool, pitch: UInt8)] = []
    for note in notes {
        events.append((note.start, true, note.pitch))
        events.append((note.start + note.duration, false, note.pitch))
    }
    events.sort { $0.time < $1.time }

    let file = try AVAudioFile(forWriting: url, settings: format.settings)
    let buffer = AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: 512)!
    let total = AVAudioFramePosition(((events.last?.time ?? 0) + 1.5) * 44100)
    var next = 0
    while engine.manualRenderingSampleTime < total {
        let now = Double(engine.manualRenderingSampleTime) / 44100
        while next < events.count, events[next].time <= now {
            let event = events[next]
            if event.on { sampler.startNote(event.pitch, withVelocity: 90, onChannel: 0) } else { sampler.stopNote(event.pitch, onChannel: 0) }
            next += 1
        }
        guard try engine.renderOffline(512, to: buffer) == .success else { break }
        try file.write(from: buffer)
    }
    engine.stop()
}
