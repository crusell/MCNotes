import Foundation
import MCNotesCore

/// A stretch of time where the model heard one key above its threshold: a grey smudge in the piano roll.
struct HeardRegion: Identifiable, Hashable, Sendable {
    let pitch: Int
    /// Seconds from the first written note (grid unit 0 of the piece).
    let start: Double
    let end: Double
    /// The mean activation, 0...1.
    let strength: Float
    /// Long enough to be a note of its own.
    let isNote: Bool

    var id: Self { self }

    /// What the note decoder asks of a frame, and of the length of a note in frames.
    private static let threshold: Float = 0.3
    private static let noteFrames = 11
    /// Shorter stretches are not drawn.
    private static let shortestFrames = 3

    /// Every stretch above the threshold, by start. `offset` is where the piece starts in the recording, in seconds.
    static func find(in activations: NoteActivations, offset: Double) -> [HeardRegion] {
        var regions: [HeardRegion] = []
        for pitch in Piece.pitchRange {
            var first: Int?
            var sum: Float = 0
            for frame in 0...activations.frameCount {
                let value = frame < activations.frameCount ? activations.value(frame: frame, pitch: pitch) : 0
                if value >= threshold {
                    if first == nil {
                        first = frame
                        sum = 0
                    }
                    sum += value
                } else if let from = first {
                    let count = frame - from
                    if count >= shortestFrames {
                        regions.append(
                            HeardRegion(
                                pitch: pitch,
                                start: Double(from) / activations.framesPerSecond - offset,
                                end: Double(frame) / activations.framesPerSecond - offset,
                                strength: sum / Float(count), isNote: count >= noteFrames))
                    }
                    first = nil
                }
            }
        }
        return regions.sorted { $0.start < $1.start }
    }

    /// The note this would be, when the piece has no note of this pitch there (within a sixteenth).
    /// `written` is the notes of the piece at this pitch.
    func candidate(among written: [PieceNote], unitsPerSecond: Double) -> Candidate? {
        guard isNote else { return nil }
        let from = start * unitsPerSecond, to = end * unitsPerSecond
        guard to > 0 else { return nil }
        let isWritten = written.contains { Double($0.start) < to + 1 && Double($0.start + $0.duration) > from - 1 }
        guard !isWritten else { return nil }
        return Candidate(region: self, start: max(0, Int(from.rounded())), duration: max(1, Int((to - from).rounded())))
    }
}

/// Heard, not written: a region and the note it would be, on the grid.
struct Candidate: Identifiable, Hashable, Sendable {
    let region: HeardRegion
    let start: Int
    let duration: Int

    var id: HeardRegion { region }
    var pitch: Int { region.pitch }
}

/// What Compare shows of the recording, beside the piece.
struct HeardAudio: Sendable {
    var regions: [HeardRegion] = []
    /// Peaks of the recording, 0...1, evenly spaced.
    var levels: [Float] = []
    var levelsPerSecond = 0.0
    /// Seconds of recording before the first written note.
    var offset = 0.0
}

/// What the lanes draw, sorted into bars: made once for a piece and what was heard, so that a bar
/// draws only what is in it, and knows by `id` whether anything changed.
struct CompareContent: Sendable {
    struct Bar: Sendable {
        /// What sounds in the bar, also what began before it.
        var regions: [HeardRegion] = []
        var notes: [PieceNote] = []
        /// The outlines to draw: the candidates in the bar and those that touch it.
        var outlines: [Candidate] = []
        /// The candidates that start in the bar: their Add buttons.
        var candidates: [Candidate] = []
        /// How many notes start in the bar.
        var written = 0
    }

    /// New for every content.
    let id = UUID()
    let time: TimeSignature
    let fifths: Int
    /// Grid units per second.
    let unitsPerSecond: Double
    /// Peaks of the recording, 0...1, evenly spaced.
    let levels: [Float]
    let levelsPerSecond: Double
    /// Seconds of recording before the first written note.
    let offset: Double
    /// The keys of the roll: those of the mockup, and more where the piece needs them.
    let lowest: Int
    let highest: Int
    private var bars: [Int: Bar] = [:]

    init(piece: Piece, heard: HeardAudio) {
        time = piece.time
        fifths = piece.fifths
        unitsPerSecond = piece.unitsPerSecond
        levels = heard.levels
        levelsPerSecond = heard.levelsPerSecond
        offset = heard.offset
        let perBar = Double(piece.unitsPerBar), perSecond = piece.unitsPerSecond
        /// The bars that a stretch of grid units is in.
        func span(_ from: Double, _ to: Double) -> Range<Int> {
            guard to > 0, to > from else { return 0..<0 }
            let first = max(0, Int((from / perBar).rounded(.down)))
            return first..<max(first + 1, Int((to / perBar).rounded(.up)))
        }
        let byPitch = Dictionary(grouping: piece.notes, by: \.pitch)
        var pitches = piece.notes.map(\.pitch)
        for region in heard.regions {
            for bar in span(region.start * perSecond, region.end * perSecond) {
                bars[bar, default: Bar()].regions.append(region)
            }
            guard let candidate = region.candidate(among: byPitch[region.pitch] ?? [], unitsPerSecond: perSecond)
            else { continue }
            pitches.append(candidate.pitch)
            bars[candidate.start / piece.unitsPerBar, default: Bar()].candidates.append(candidate)
            // The outline is a little wider than the note.
            for bar in span(Double(candidate.start) - 1, Double(candidate.start + candidate.duration) + 1) {
                bars[bar, default: Bar()].outlines.append(candidate)
            }
        }
        for note in piece.notes {
            bars[note.start / piece.unitsPerBar, default: Bar()].written += 1
            for bar in span(Double(note.start), Double(note.start + note.duration)) {
                bars[bar, default: Bar()].notes.append(note)
            }
        }
        lowest = min(40, (pitches.min() ?? 40) - 1)
        highest = max(86, (pitches.max() ?? 86) + 1)
    }

    func bar(_ index: Int) -> Bar { bars[index] ?? Bar() }
}
