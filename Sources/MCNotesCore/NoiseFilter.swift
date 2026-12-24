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
    /// `progress` gets the fraction done. Throws `CancellationError` when the surrounding task is cancelled.
    public static func removeSteadyNoise(_ samples: [Float], progress: (Double) -> Void = { _ in }) throws -> [Float] {
        // Worked through in stretches of about a minute, so memory stays flat for long recordings.
        let stretch = 60 * BasicPitch.sampleRate
        let parts = max(1, Int((Double(samples.count) / stretch).rounded()))
        guard parts > 1 else { return denoise(samples) }
        var out: [Float] = []
        out.reserveCapacity(samples.count)
        for part in 0..<parts {
            try Task.checkCancellation()
            progress(Double(part) / Double(parts))
            out += denoise(Array(samples[(samples.count * part / parts)..<(samples.count * (part + 1) / parts)]))
        }
        return out
    }

    private static func denoise(_ samples: [Float]) -> [Float] {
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
    /// Throws `CancellationError` when the surrounding task is cancelled.
    public static func removeUnstruckNotes(_ notes: [Note], samples: [Float]) throws -> [Note] {
        let rate = BasicPitch.sampleRate
        return try notes.filter { note in
            guard note.pitch >= 84 else { return true }
            try Task.checkCancellation()
            // Spectrum of this note only, from just before its start to its end.
            let from = max(0, Int((note.start - 0.05) * rate))
            let to = min(samples.count, Int(note.end * rate))
            guard to > from else { return true }
            let spectrum = Spectrogram(Array(samples[from..<to]))
            let offset = Double(from) / rate
            let frequency = 440 * pow(2, Double(note.pitch - 69) / 12)
            let bin = Int((frequency * Double(Spectrogram.size) / rate).rounded())
            var loudest = 0
            var loudestEnergy: Float = 0
            for frame in 0..<spectrum.frameCount {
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
            return loudest <= spectrum.frame(at: note.start + 0.1 - offset)
        }
    }

    /// Drops notes the model "hears" in the background while nobody plays: the sound under such a note is
    /// barely above the quietest moments of the take and far below the loud notes.
    /// A note stays if it is at least 10 dB above the quiet level or within 20 dB of the loud notes.
    public static func removeFaintNotes(_ notes: [Note], samples: [Float]) -> [Note] {
        let rate = BasicPitch.sampleRate
        func power(_ from: Int, _ to: Int) -> Float {
            let range = max(0, from)..<min(samples.count, to)
            guard !range.isEmpty else { return 0 }
            return range.reduce(Float(0)) { $0 + samples[$1] * samples[$1] } / Float(range.count)
        }
        let frame = Int(0.05 * rate)
        let frames = stride(from: 0, to: samples.count - frame, by: frame).map { power($0, $0 + frame) }.sorted()
        let levels = notes.map { power(Int($0.start * rate), Int($0.end * rate)) }
        guard !frames.isEmpty, !levels.isEmpty else { return notes }
        let quiet = frames[frames.count / 20]
        let loud = levels.sorted()[levels.count * 9 / 10]
        return zip(notes, levels).filter { $1 > quiet * 10 || $1 > loud / 100 }.map(\.0)
    }
}
