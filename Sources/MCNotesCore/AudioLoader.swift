import AVFoundation

public struct AudioError: LocalizedError, CustomStringConvertible {
    public let description: String
    public var errorDescription: String? { description }

    public init(description: String) {
        self.description = description
    }
}

public enum AudioLoader {
    /// Reads any audio file Core Audio understands and returns mono samples at 22050 Hz.
    public static func load(_ url: URL) throws -> [Float] {
        let file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        let chunk: AVAudioFrameCount = 32768
        guard file.length > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: chunk),
              let mono = AVAudioFormat(standardFormatWithSampleRate: format.sampleRate, channels: 1),
              let monoBuffer = AVAudioPCMBuffer(pcmFormat: mono, frameCapacity: chunk),
              let target = AVAudioFormat(standardFormatWithSampleRate: BasicPitch.sampleRate, channels: 1),
              let converter = AVAudioConverter(from: mono, to: target),
              let out = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: chunk)
        else { throw AudioError(description: "Empty or unreadable audio file: \(url.path)") }

        // The file is read a chunk at a time, so only the 22050 Hz result is held in memory.
        let channels = Int(format.channelCount)
        var samples: [Float] = []
        samples.reserveCapacity(Int(Double(file.length) * BasicPitch.sampleRate / format.sampleRate) + 1)
        var readError: Error?
        while true {
            var error: NSError?
            let status = converter.convert(to: out, error: &error) { _, inputStatus in
                inputStatus.pointee = .endOfStream
                guard readError == nil, file.framePosition < file.length else { return nil }
                do { try file.read(into: buffer, frameCount: chunk) } catch {
                    readError = error
                    return nil
                }
                guard buffer.frameLength > 0, let source = buffer.floatChannelData,
                      let monoData = monoBuffer.floatChannelData?[0]
                else { return nil }
                // Downmix to mono by averaging channels.
                for i in 0..<Int(buffer.frameLength) {
                    var sum: Float = 0
                    for c in 0..<channels { sum += source[c][i] }
                    monoData[i] = sum / Float(channels)
                }
                monoBuffer.frameLength = buffer.frameLength
                inputStatus.pointee = .haveData
                return monoBuffer
            }
            if let error = readError ?? error { throw error }
            if let data = out.floatChannelData?[0] {
                samples.append(contentsOf: UnsafeBufferPointer(start: data, count: Int(out.frameLength)))
            }
            if status != .haveData { break }
        }
        return samples
    }
}
