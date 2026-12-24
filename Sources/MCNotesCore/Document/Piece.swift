import Foundation

public struct TimeSignature: Codable, Hashable, Sendable {
    public var beats: Int
    public var beatUnit: Int

    public init(beats: Int = 4, beatUnit: Int = 4) {
        self.beats = beats
        self.beatUnit = beatUnit
    }

    /// From a file: values that no bar can have are replaced, so that reading never crashes later.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        beats = min(max(try container.decode(Int.self, forKey: .beats), 1), 32)
        let unit = try container.decode(Int.self, forKey: .beatUnit)
        beatUnit = [2, 4, 8, 16].contains(unit) ? unit : 4
    }

    /// The metres on offer.
    public static let choices: [TimeSignature] = [
        (2, 4), (3, 4), (4, 4), (5, 4), (6, 4), (2, 2), (3, 8), (5, 8), (6, 8), (7, 8), (9, 8), (12, 8),
    ].map { TimeSignature(beats: $0.0, beatUnit: $0.1) }

    /// Grid units (sixteenths) in one bar.
    public var unitsPerBar: Int { beats * 16 / beatUnit }

    /// Bars needed for music that ends at grid unit `end`. At least one.
    public func barCount(end: Int) -> Int { max(1, (end + unitsPerBar - 1) / unitsPerBar) }

    /// Grid units in one felt beat: a dotted quarter in 6/8, otherwise the whole bar (no extra splitting).
    var unitsPerGroup: Int { beatUnit == 8 && beats % 3 == 0 ? 6 : unitsPerBar }
}

public enum Hand: String, Codable, Sendable {
    case right, left
}

public struct PieceNote: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var pitch: Int  // MIDI number
    public var start: Int  // in grid units from the start of the piece; 1 unit = a sixteenth
    public var duration: Int  // grid units, >= 1
    public var hand: Hand
    public var spelling: Int?  // nil = from key; -1 flat, 0 natural, 1 sharp: how to write a black key

    public init(id: UUID = UUID(), pitch: Int, start: Int, duration: Int, hand: Hand, spelling: Int? = nil) {
        self.id = id
        self.pitch = pitch
        self.start = start
        self.duration = duration
        self.hand = hand
        self.spelling = spelling
    }
}

/// A piece of piano music on a sixteenth-note grid: what the app stores, edits, draws and plays.
public struct Piece: Codable, Equatable, Sendable {
    public static let pitchRange = 21...108  // the piano: A0...C8
    public static let bpmRange = 20.0...300.0

    public var title: String
    public var bpm: Double  // quarter notes per minute
    public var time: TimeSignature
    public var fifths: Int  // key signature: -7...7
    /// Kept sorted by start, then pitch, and valid: pitch on the piano, start >= 0, duration >= 1.
    public var notes: [PieceNote] {
        get { stored }
        set { stored = Piece.valid(newValue) }
    }
    private var stored: [PieceNote]

    private enum CodingKeys: String, CodingKey {
        case title, bpm, time, fifths
        case stored = "notes"
    }

    public init(title: String, bpm: Double = 120, time: TimeSignature = TimeSignature(), fifths: Int = 0, notes: [PieceNote] = []) {
        self.title = title
        self.bpm = bpm
        self.time = time
        self.fifths = fifths
        stored = Piece.valid(notes)
    }

    /// From a file: tempo and key are brought into range and the notes are made valid, as in `init`.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let bpm = try container.decode(Double.self, forKey: .bpm)
        self.init(
            title: try container.decode(String.self, forKey: .title),
            bpm: min(max(bpm, Piece.bpmRange.lowerBound), Piece.bpmRange.upperBound),
            time: try container.decode(TimeSignature.self, forKey: .time),
            fifths: min(max(try container.decode(Int.self, forKey: .fifths), -7), 7),
            notes: try container.decode([PieceNote].self, forKey: .stored))
    }

    public var unitsPerBar: Int { time.unitsPerBar }

    /// Grid units (sixteenths) per second at the written tempo.
    public var unitsPerSecond: Double { bpm / 60 * 4 }

    public var barCount: Int {
        time.barCount(end: notes.map { $0.start + $0.duration }.max() ?? 0)
    }

    private static func valid(_ notes: [PieceNote]) -> [PieceNote] {
        notes.map(valid).sorted(by: inOrder)
    }

    private static func valid(_ note: PieceNote) -> PieceNote {
        var note = note
        note.pitch = min(max(note.pitch, pitchRange.lowerBound), pitchRange.upperBound)
        note.start = max(0, note.start)
        note.duration = max(1, note.duration)
        return note
    }

    /// By start, then pitch; the right hand and then the id settle ties, so the order never depends on history.
    private static func inOrder(_ a: PieceNote, _ b: PieceNote) -> Bool {
        if a.start != b.start { return a.start < b.start }
        if a.pitch != b.pitch { return a.pitch < b.pitch }
        if a.hand != b.hand { return a.hand == .right }
        return a.id.uuidString < b.id.uuidString
    }

    // MARK: Editing. Unknown ids are ignored.

    @discardableResult
    public mutating func add(pitch: Int, start: Int, duration: Int, hand: Hand) -> PieceNote.ID {
        let note = PieceNote(pitch: pitch, start: start, duration: duration, hand: hand)
        notes.append(note)
        return note.id
    }

    public mutating func remove(_ id: PieceNote.ID) {
        notes.removeAll { $0.id == id }
    }

    public mutating func setPitch(_ id: PieceNote.ID, to pitch: Int) {
        change(id) { $0.pitch = pitch }
    }

    public mutating func move(_ id: PieceNote.ID, toStart start: Int) {
        change(id) { $0.start = start }
    }

    public mutating func setDuration(_ id: PieceNote.ID, to duration: Int) {
        change(id) { $0.duration = duration }
    }

    public mutating func setHand(_ id: PieceNote.ID, to hand: Hand) {
        change(id) { $0.hand = hand }
    }

    public mutating func setSpelling(_ id: PieceNote.ID, to spelling: Int?) {
        change(id) { $0.spelling = spelling }
    }

    private mutating func change(_ id: PieceNote.ID, _ edit: (inout PieceNote) -> Void) {
        guard let index = stored.firstIndex(where: { $0.id == id }) else { return }
        let old = stored[index]
        var note = old
        edit(&note)
        note = Piece.valid(note)
        stored[index] = note
        // Only these decide the order; other edits (and every tick of a drag that stays in place) skip the sort.
        if (note.start, note.pitch, note.hand) != (old.start, old.pitch, old.hand) { stored.sort(by: Piece.inOrder) }
    }

    // MARK: Output

    /// MusicXML with the right hand on the upper staff and the left hand on the lower.
    public func musicXML() -> String {
        let staves = [Hand.right, .left].map { hand in
            notes.filter { $0.hand == hand }
                .map { QuantizedNote(start: $0.start, duration: $0.duration, pitch: $0.pitch, spelling: $0.spelling) }
        }
        return MusicXML.string(staves: staves, bpm: bpm, time: time, fifths: fifths, title: title)
    }

    /// A MIDI file of the notes as written, at the piece's tempo.
    public func midi() -> Data {
        let step = 60 / bpm / 4
        return MIDIWriter.data(
            notes: notes.map {
                Note(start: Double($0.start) * step, end: Double($0.start + $0.duration) * step, pitch: $0.pitch, amplitude: 0.7)
            },
            bpm: bpm)
    }

    /// How a pitch is written: its letter (0 = C ... 6 = B), its sign (1 sharp, -1 flat, 0 none) and
    /// its octave. The line or space it sits on is that of `pitch - alter`.
    public static func spelling(_ pitch: Int, fifths: Int, spelling: Int?) -> (letter: Int, alter: Int, octave: Int) {
        MusicXML.spell(pitch, fifths: fifths, spelling: spelling)
    }

    /// The written name of a pitch, like "E5" or "F♯4".
    public static func pitchName(_ pitch: Int, fifths: Int, spelling: Int?) -> String {
        let name = MusicXML.spell(pitch, fifths: fifths, spelling: spelling)
        return MusicXML.letters[name.letter] + (name.alter > 0 ? "♯" : name.alter < 0 ? "♭" : "") + String(name.octave)
    }

    /// Whether a pitch belongs to the scale of the key signature.
    public static func isInKey(_ pitch: Int, fifths: Int) -> Bool {
        let pitchClass = (pitch % 12 + 12) % 12
        return (0..<7).contains { (MusicXML.naturals[$0] + MusicXML.keyAlter($0, fifths: fifths) + 12) % 12 == pitchClass }
    }

    /// The major key (as sharps or flats, -6...6) whose profile fits the notes best, weighted by note length.
    /// Notes outside a key's scale count against it, so the key chosen needs few accidentals.
    public static func detectKey(_ notes: [PieceNote]) -> Int {
        // Krumhansl-Kessler major key profile, from the tonic upwards; the five notes outside the scale
        // cost as much as the tonic gains.
        let profile = [6.35, -6.35, 3.48, -6.35, 4.38, 4.09, -6.35, 5.19, -6.35, 3.66, -6.35, 2.88]
        var weight = [Double](repeating: 0, count: 12)
        for note in notes { weight[(note.pitch % 12 + 12) % 12] += Double(note.duration) }

        var best = (fifths: 0, score: -Double.infinity)
        // Fewest accidentals first, so that ties go to the simpler key.
        for fifths in [0, 1, -1, 2, -2, 3, -3, 4, -4, 5, -5, 6, -6] {
            let tonic = ((fifths * 7) % 12 + 12) % 12
            let score = (0..<12).reduce(0) { $0 + weight[$1] * profile[($1 - tonic + 12) % 12] }
            if score > best.score + 1e-9 { best = (fifths, score) }
        }
        return best.fifths
    }
}
