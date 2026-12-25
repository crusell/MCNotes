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

/// A note as the model heard it, with how sure the model was that a key went down at its start (0...1;
/// 0 for a note found from its sound alone).
struct HeardNote {
    var note: Note
    var onset: Float
}

/// Port of `output_to_notes_polyphonic` from `basic_pitch/note_creation.py`, with one addition:
/// a clear key strike gives a note however short its sound is.
public enum NoteDecoder {
    /// `strongOnset`: from this onset level a note is kept even when its sound fades at once, as the
    /// treble of a piano does in a phone recording. `NoteCleanup` sorts out the short notes afterwards.
    static func heard(
        _ activations: Activations,
        onsetThreshold: Float = 0.5,
        strongOnset: Float = 0.6,
        frameThreshold: Float = 0.3,
        minNoteLength: Int = 11,
        energyTolerance: Int = 11
    ) -> [HeardNote] {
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
        var found: [(start: Int, end: Int, f: Int, onset: Float)] = []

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
            let onset = activations.onsets[start * p + f]
            if i - start <= minNoteLength, onset < strongOnset { continue }
            for t in start..<i { clear(t, f) }
            found.append((start, i, f, onset))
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
            found.append((start, end, f, 0))
        }

        return found.map { note in
            var sum: Float = 0
            for t in note.start..<note.end { sum += frames[t * p + note.f] }
            return HeardNote(
                note: Note(
                    start: BasicPitch.time(frame: note.start),
                    end: BasicPitch.time(frame: note.end),
                    pitch: note.f + 21,
                    amplitude: sum / Float(note.end - note.start)),
                onset: note.onset)
        }
        .sorted { ($0.note.start, $0.note.pitch) < ($1.note.start, $1.note.pitch) }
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
