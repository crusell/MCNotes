import Accelerate
import Foundation

/// How loud the fundamental of every piano key is through a take, measured from the sound itself.
struct KeyLevels {
    private let frameCount: Int
    private var power: [Float] = []  // frameCount × 88

    init(_ samples: [Float]) {
        let size = Spectrogram.size
        frameCount = samples.count < size ? 0 : (samples.count - size) / Spectrogram.hop + 1
        guard frameCount > 0 else { return }
        let setup = vDSP_DFT_zop_CreateSetup(nil, vDSP_Length(size), .FORWARD)!
        defer { vDSP_DFT_DestroySetup(setup) }
        let bins = (21...108).map { Int((Self.frequency($0) * Double(size) / BasicPitch.sampleRate).rounded()) }
        let zeros = [Float](repeating: 0, count: size)
        var re = zeros
        var im = zeros
        power.reserveCapacity(frameCount * bins.count)
        for frame in 0..<frameCount {
            let start = frame * Spectrogram.hop
            vDSP_DFT_Execute(setup, vDSP.multiply(samples[start..<(start + size)], Spectrogram.window), zeros, &re, &im)
            for bin in bins {
                power.append(((bin - 1)...(bin + 1)).reduce(0) { $0 + re[$1] * re[$1] + im[$1] * im[$1] })
            }
        }
    }

    static func frequency(_ pitch: Int) -> Double { 440 * pow(2, Double(pitch - 69) / 12) }

    /// The power the key stays above nine tenths of the time: the quiet of the take at that pitch.
    func quiet(_ pitch: Int) -> Float {
        guard frameCount > 0 else { return 0 }
        return (0..<frameCount).map { power[$0 * 88 + pitch - 21] }.sorted()[frameCount / 10]
    }

    /// Power around the key's fundamental in the stretch of sound (93 ms) centred on `time`;
    /// 0 outside the take.
    func power(_ pitch: Int, at time: Double) -> Float {
        let frame = Int(((time * BasicPitch.sampleRate - Double(Spectrogram.size / 2)) / Double(Spectrogram.hop)).rounded())
        guard frame >= 0, frame < frameCount else { return 0 }
        return power[frame * 88 + pitch - 21]
    }

    /// How many times louder the key is just after `time` than just before it. A struck string jumps;
    /// a string that only goes on sounding stays near 1 or falls.
    func rise(_ pitch: Int, at time: Double) -> Float {
        power(pitch, at: time + 0.06) / max(power(pitch, at: time - 0.07), .leastNormalMagnitude)
    }
}

/// Turns what the model heard into the notes that were played, by checking against the sound:
/// `played` says which notes there are, `sustained` how long they last.
enum NoteCleanup {
    /// Shorter than this, a note has to prove itself.
    static let short = 0.2

    static func played(_ heard: [HeardNote], levels: KeyLevels) -> [Note] {
        let merged = Dictionary(grouping: heard, by: \.note.pitch).values.flatMap { mergeHeld($0, levels: levels) }
        let kept = merged.filter { candidate in
            let note = candidate.note
            guard note.end - note.start < short else { return true }
            // A short note is a key strike the model is sure of, that the sound shows too.
            guard candidate.onset >= 0.6, levels.rise(note.pitch, at: note.start) >= 2 else { return false }
            if note.amplitude >= 0.35 { return true }
            // A faint one is real only in the treble, which fades at once in a phone recording, and not
            // when it is an overtone of a lower key struck at the same moment.
            return note.pitch >= 72 && !merged.contains { lower in
                [12, 19, 24].contains(note.pitch - lower.note.pitch)
                    && abs(lower.note.start - note.start) <= 0.12 && lower.onset >= candidate.onset
            }
        }
        return kept.map(\.note).sorted { ($0.start, $0.pitch) < ($1.start, $1.pitch) }
    }

    /// Joins the pieces of one key's notes that belong to a single strike. The model starts a new note in
    /// a held one when other keys go down, and sometimes hears a strike a moment before the note.
    private static func mergeHeld(_ notes: [HeardNote], levels: KeyLevels) -> [HeardNote] {
        var result: [HeardNote] = []
        for next in notes.sorted(by: { $0.note.start < $1.note.start }) {
            if let last = result.last, next.note.start - last.note.end <= 0.04,
                last.note.end - last.note.start < 0.11
                    || next.onset < 0.8 && levels.rise(next.note.pitch, at: next.note.start) < 1.5
            {
                result[result.count - 1].note.end = next.note.end
                result[result.count - 1].note.amplitude = max(last.note.amplitude, next.note.amplitude)
                result[result.count - 1].onset = max(last.onset, next.onset)
            } else {
                result.append(next)
            }
        }
        return result
    }

    /// Lets every note last as long as its string sounds: until it has fallen to a thousandth of its loudest,
    /// has sunk into the quiet of the take, or the same key is struck again. The model lets go of quiet
    /// notes long before the pianist does. A string rings on about a tenth of a second after its key is
    /// let go; that much is taken off again.
    static func sustained(_ notes: [Note], levels: KeyLevels) -> [Note] {
        let step = Double(Spectrogram.hop) / BasicPitch.sampleRate
        var result = notes
        for (pitch, indices) in Dictionary(grouping: notes.indices, by: { notes[$0].pitch }) {
            let ordered = indices.sorted { notes[$0].start < notes[$1].start }
            let quiet = 3 * levels.quiet(pitch)
            for (position, index) in ordered.enumerated() {
                let note = notes[index]
                let limit = position + 1 < ordered.count ? notes[ordered[position + 1]].start : .infinity
                let loudest = stride(from: note.start, through: note.start + 0.15, by: step)
                    .map { levels.power(pitch, at: $0) }.max() ?? 0
                let silent = max(loudest / 1000, quiet)
                // Strings beat: the note is over only when it has stayed silent for a tenth of a second.
                var end = note.end
                var time = note.end + step
                while time < limit, time - end <= 0.1 {
                    if levels.power(pitch, at: time) > silent { end = time }
                    time += step
                }
                result[index].end = max(note.end, end - 0.1)
            }
        }
        return result
    }
}
