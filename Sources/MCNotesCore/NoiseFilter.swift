import Accelerate
import Foundation

/// Short-time spectrum of a signal (2048-sample frames, 512 hop, square-root Hann window).
struct Spectrogram {
    static let size = 2048
    static let hop = 512
    static let bins = size / 2 + 1
    static let window: [Float] = (0..<size).map { (0.5 - 0.5 * cos(2 * .pi * Float($0) / Float(size))).squareRoot() }

    let sampleCount: Int
    private(set) var frameCount = 0
    var real: [Float] = []  // frameCount × bins
    var imaginary: [Float] = []

    init(_ samples: [Float]) {
        sampleCount = samples.count
        let setup = vDSP_DFT_zop_CreateSetup(nil, vDSP_Length(Self.size), .FORWARD)!
        defer { vDSP_DFT_DestroySetup(setup) }
        let pad = [Float](repeating: 0, count: Self.size)
        let padded = pad + samples + pad
        var re = pad
        var im = pad
        for start in stride(from: 0, through: padded.count - Self.size, by: Self.hop) {
            let frame = vDSP.multiply(padded[start..<(start + Self.size)], Self.window)
            vDSP_DFT_Execute(setup, frame, pad, &re, &im)
            real += re.prefix(Self.bins)
            imaginary += im.prefix(Self.bins)
            frameCount += 1
        }
    }

    func magnitude(frame: Int, bin: Int) -> Float {
        let i = frame * Self.bins + bin
        return (real[i] * real[i] + imaginary[i] * imaginary[i]).squareRoot()
    }

    /// Frame whose window is centred on `time` (seconds).
    func frame(at time: Double) -> Int {
        let centre = time * BasicPitch.sampleRate + Double(Self.size / 2)
        return min(frameCount - 1, max(0, Int((centre / Double(Self.hop)).rounded())))
    }

    /// Inverse transform by overlap-add.
    func samples() -> [Float] {
        let size = Self.size
        let setup = vDSP_DFT_zop_CreateSetup(nil, vDSP_Length(size), .INVERSE)!
        defer { vDSP_DFT_DestroySetup(setup) }
        var out = [Float](repeating: 0, count: sampleCount + 2 * size)
        var re = [Float](repeating: 0, count: size)
        var im = re
        var timeRe = re
        var timeIm = re
        // Windows overlap four times and their squares sum to 2; the inverse transform scales by `size`.
        let scale = 1 / Float(2 * size)
        for frame in 0..<frameCount {
            let base = frame * Self.bins
            for k in 0..<Self.bins {
                re[k] = real[base + k]
                im[k] = imaginary[base + k]
            }
            for k in 1..<(size / 2) {
                re[size - k] = re[k]
                im[size - k] = -im[k]
            }
            vDSP_DFT_Execute(setup, re, im, &timeRe, &timeIm)
            let start = frame * Self.hop
            for i in 0..<size { out[start + i] += timeRe[i] * Self.window[i] * scale }
        }
        return Array(out[size..<(size + sampleCount)])
    }
}

public enum NoiseFilter {
    /// Removes sound that is present all the time at a fixed pitch or level: mains hum, fans, hiss.
    /// Per frequency bin, the level that is exceeded 90% of the time is taken as noise and subtracted twice over.
    public static func removeSteadyNoise(_ samples: [Float]) -> [Float] {
        var spectrum = Spectrogram(samples)
        let frames = spectrum.frameCount
        guard frames >= 10 else { return samples }
        for bin in 0..<Spectrogram.bins {
            let magnitudes = (0..<frames).map { spectrum.magnitude(frame: $0, bin: bin) }
            let floor = magnitudes.sorted()[frames / 10]
            guard floor > 0 else { continue }
            for frame in 0..<frames {
                let gain = max(0, 1 - 2 * floor / max(magnitudes[frame], .leastNonzeroMagnitude))
                spectrum.real[frame * Spectrogram.bins + bin] *= gain
                spectrum.imaginary[frame * Spectrogram.bins + bin] *= gain
            }
        }
        return spectrum.samples()
    }

    /// Drops high notes (C6 and up) that are not struck: a piano note is loudest right at its start,
    /// while a whistle or bird call swells. Lower notes are left alone, because there a later bass
    /// note's overtone can legitimately make a held note's pitch grow louder.
    public static func removeUnstruckNotes(_ notes: [Note], samples: [Float]) -> [Note] {
        let spectrum = Spectrogram(samples)
        return notes.filter { note in
            guard note.pitch >= 84 else { return true }
            let frequency = 440 * pow(2, Double(note.pitch - 69) / 12)
            let bin = Int((frequency * Double(Spectrogram.size) / BasicPitch.sampleRate).rounded())
            let first = spectrum.frame(at: note.start - 0.05)
            let last = spectrum.frame(at: note.end)
            var loudest = first
            var loudestEnergy: Float = 0
            for frame in first...max(first, last) {
                var energy: Float = 0
                for b in (bin - 1)...(bin + 1) where b < Spectrogram.bins {
                    let magnitude = spectrum.magnitude(frame: frame, bin: b)
                    energy += magnitude * magnitude
                }
                if energy > loudestEnergy {
                    loudestEnergy = energy
                    loudest = frame
                }
            }
            return loudest <= spectrum.frame(at: note.start + 0.1)
        }
    }
}

public enum Transcriber {
    /// Samples (22050 Hz mono) to notes. With `filter`, background sound is removed first.
    public static func notes(samples: [Float], filter: Bool = true) throws -> [Note] {
        let audio = filter ? NoiseFilter.removeSteadyNoise(samples) : samples
        let notes = NoteDecoder.decode(try BasicPitch.run(samples: audio))
        return filter ? NoiseFilter.removeUnstruckNotes(notes, samples: audio) : notes
    }
}
