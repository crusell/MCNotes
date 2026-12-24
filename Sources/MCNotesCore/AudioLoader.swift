import AVFoundation

public struct AudioError: Error, CustomStringConvertible {
    public let description: String

    public init(description: String) {
        self.description = description
    }
}

public enum AudioLoader {
    /// Reads any audio file Core Audio understands and returns mono samples at 22050 Hz.
    public static func load(_ url: URL) throws -> [Float] {
        let file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        guard file.length > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(file.length)),
              let mono = AVAudioFormat(standardFormatWithSampleRate: format.sampleRate, channels: 1),
              let target = AVAudioFormat(standardFormatWithSampleRate: BasicPitch.sampleRate, channels: 1)
        else { throw AudioError(description: "Empty or unreadable audio file: \(url.path)") }
        try file.read(into: buffer)

        // Downmix to mono by averaging channels.
        let count = Int(buffer.frameLength)
        let channels = Int(format.channelCount)
        guard let source = buffer.floatChannelData,
              let monoBuffer = AVAudioPCMBuffer(pcmFormat: mono, frameCapacity: buffer.frameLength),
              let monoData = monoBuffer.floatChannelData?[0]
        else { throw AudioError(description: "Unsupported audio format: \(url.path)") }
        for i in 0..<count {
            var sum: Float = 0
            for c in 0..<channels { sum += source[c][i] }
            monoData[i] = sum / Float(channels)
        }
        monoBuffer.frameLength = buffer.frameLength

        guard let converter = AVAudioConverter(from: mono, to: target) else {
            throw AudioError(description: "Cannot resample \(format.sampleRate) Hz audio")
        }
        var samples: [Float] = []
        var delivered = false
        while true {
            guard let out = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: 32768) else { break }
            var error: NSError?
            let status = converter.convert(to: out, error: &error) { _, inputStatus in
                if delivered {
                    inputStatus.pointee = .endOfStream
                    return nil
                }
                delivered = true
                inputStatus.pointee = .haveData
                return monoBuffer
            }
            if let error { throw error }
            if let data = out.floatChannelData?[0] {
                samples.append(contentsOf: UnsafeBufferPointer(start: data, count: Int(out.frameLength)))
            }
            if status != .haveData { break }
        }
        return samples
    }
}
