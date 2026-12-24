import Foundation

public struct Note: Equatable, Codable, Sendable {
    public var start: Double  // seconds
    public var end: Double
    public var pitch: Int  // MIDI number
    public var amplitude: Float  // 0...1

    public init(start: Double, end: Double, pitch: Int, amplitude: Float) {
        self.start = start
        self.end = end
        self.pitch = pitch
        self.amplitude = amplitude
    }
}

/// Port of `output_to_notes_polyphonic` from `basic_pitch/note_creation.py`.
public enum NoteDecoder {
    public static func decode(
        _ activations: Activations,
        onsetThreshold: Float = 0.5,
        frameThreshold: Float = 0.3,
        minNoteLength: Int = 11,
        energyTolerance: Int = 11
    ) -> [Note] {
        let n = activations.frameCount
        let p = BasicPitch.pitchCount
        guard n > 2 else { return [] }
        let frames = activations.notes
        let onsets = inferredOnsets(onsets: activations.onsets, frames: frames, n: n, p: p)

        // Onsets: local maxima over time above the threshold, visited backwards in time.
        var peaks: [(t: Int, f: Int)] = []
        for t in 1..<(n - 1) {
            for f in 0..<p {
                let v = onsets[t * p + f]
                if v >= onsetThreshold, v > onsets[(t - 1) * p + f], v > onsets[(t + 1) * p + f] {
                    peaks.append((t, f))
                }
            }
        }

        var energy = frames
        var found: [(start: Int, end: Int, f: Int)] = []

        func clear(_ t: Int, _ f: Int) {
            energy[t * p + f] = 0
            if f < p - 1 { energy[t * p + f + 1] = 0 }
            if f > 0 { energy[t * p + f - 1] = 0 }
        }

        for (start, f) in peaks.reversed() {
            var i = start + 1
            var k = 0
            while i < n - 1, k < energyTolerance {
                k = energy[i * p + f] < frameThreshold ? k + 1 : 0
                i += 1
            }
            i -= k
            if i - start <= minNoteLength { continue }
            for t in start..<i { clear(t, f) }
            found.append((start, i, f))
        }

        // "Melodia trick": pick up notes whose onset was missed, starting from the strongest leftover energy.
        while true {
            var best: Float = 0
            var bestIndex = 0
            for (index, value) in energy.enumerated() where value > best {
                best = value
                bestIndex = index
            }
            if best <= frameThreshold { break }
            let mid = bestIndex / p
            let f = bestIndex % p
            energy[bestIndex] = 0

            var i = mid + 1
            var k = 0
            while i < n - 1, k < energyTolerance {
                k = energy[i * p + f] < frameThreshold ? k + 1 : 0
                clear(i, f)
                i += 1
            }
            let end = i - 1 - k

            i = mid - 1
            k = 0
            while i > 0, k < energyTolerance {
                k = energy[i * p + f] < frameThreshold ? k + 1 : 0
                clear(i, f)
                i -= 1
            }
            let start = i + 1 + k

            if end - start <= minNoteLength { continue }
            found.append((start, end, f))
        }

        return found.map { note in
            var sum: Float = 0
            for t in note.start..<note.end { sum += frames[t * p + note.f] }
            return Note(
                start: BasicPitch.time(frame: note.start),
                end: BasicPitch.time(frame: note.end),
                pitch: note.f + 21,
                amplitude: sum / Float(note.end - note.start)
            )
        }
        .sorted { ($0.start, $0.pitch) < ($1.start, $1.pitch) }
    }

    /// Port of `get_infered_onsets`: adds onsets where frame energy rises sharply.
    private static func inferredOnsets(onsets: [Float], frames: [Float], n: Int, p: Int) -> [Float] {
        var diff = [Float](repeating: 0, count: n * p)
        var maxDiff: Float = 0
        for t in 2..<n {
            for f in 0..<p {
                let v = frames[t * p + f]
                let d = max(0, min(v - frames[(t - 1) * p + f], v - frames[(t - 2) * p + f]))
                diff[t * p + f] = d
                maxDiff = max(maxDiff, d)
            }
        }
        guard maxDiff > 0 else { return onsets }
        let scale = (onsets.max() ?? 0) / maxDiff
        return zip(onsets, diff).map { max($0, $1 * scale) }
    }
}
