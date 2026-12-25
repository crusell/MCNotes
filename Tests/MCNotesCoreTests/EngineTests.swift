import XCTest
@testable import MCNotesCore

/// What happens between the model and the written notes: which notes count as played, how long they
/// last, and which hand gets them.
final class EngineTests: XCTestCase {
    static let rate = BasicPitch.sampleRate

    /// `seconds` of silence with tones added: each starts at `start` at `level` and fades by `decay` per second.
    func sound(seconds: Double, tones: [(pitch: Int, start: Double, end: Double, level: Float, decay: Double)]) -> [Float] {
        var samples = [Float](repeating: 0, count: Int(seconds * Self.rate))
        for tone in tones {
            let frequency = KeyLevels.frequency(tone.pitch)
            for i in Int(tone.start * Self.rate)..<Int(tone.end * Self.rate) {
                let time = Double(i) / Self.rate
                samples[i] += tone.level * Float(exp(-tone.decay * (time - tone.start)) * sin(2 * .pi * frequency * time))
            }
        }
        return samples
    }

    func heard(_ pitch: Int, _ start: Double, _ end: Double, onset: Float, amplitude: Float = 0.6) -> HeardNote {
        HeardNote(note: Note(start: start, end: end, pitch: pitch, amplitude: amplitude), onset: onset)
    }

    /// A clear strike is a note even when the model hears its sound for only a moment; a vague one is not.
    func testAClearStrikeIsANoteHoweverShort() {
        func notes(onset: Float) -> [HeardNote] {
            let frames = 40
            var activations = Activations(
                frameCount: frames, notes: [Float](repeating: 0, count: frames * 88), onsets: [Float](repeating: 0, count: frames * 88))
            let key = 79 - 21
            activations.onsets[10 * 88 + key] = onset
            for frame in 10..<14 { activations.notes[frame * 88 + key] = 0.4 }
            return NoteDecoder.heard(activations)
        }
        XCTAssertEqual(notes(onset: 0.8).map(\.note.pitch), [79])
        XCTAssertEqual(notes(onset: 0.55).count, 0)
    }

    /// The model starts a new note in a held one when other keys go down. Without a new strike in the
    /// sound, the two halves are one note.
    func testAHeldNoteIsNotSplit() {
        let samples = sound(seconds: 2.5, tones: [(69, 0.2, 2, 0.3, 1)])
        let notes = NoteCleanup.played(
            [heard(69, 0.2, 1, onset: 0.9), heard(69, 1, 1.8, onset: 0.6)], levels: KeyLevels(samples))
        XCTAssertEqual(notes.map(\.start), [0.2])
        XCTAssertGreaterThanOrEqual(notes[0].end, 1.8)
    }

    /// A key struck again stays two notes.
    func testAKeyStruckAgainIsTwoNotes() {
        let samples = sound(seconds: 2.5, tones: [(69, 0.2, 1, 0.3, 3), (69, 1, 2, 0.3, 3)])
        let notes = NoteCleanup.played(
            [heard(69, 0.2, 1, onset: 0.9), heard(69, 1, 1.8, onset: 0.6)], levels: KeyLevels(samples))
        XCTAssertEqual(notes.map(\.start), [0.2, 1])
    }

    /// Short notes: a struck treble note stays although the model barely hears its sound; a faint low
    /// one, a vague one and an overtone of a lower key struck with it go.
    func testShortNotesHaveToProveThemselves() {
        let samples = sound(seconds: 2, tones: [(84, 0.5, 1, 0.3, 8), (48, 0.5, 1, 0.3, 2), (60, 1.2, 1.8, 0.3, 2), (72, 1.2, 1.8, 0.1, 8)])
        let notes = NoteCleanup.played(
            [
                heard(84, 0.5, 0.55, onset: 0.8, amplitude: 0.2),
                heard(48, 0.5, 0.6, onset: 0.8, amplitude: 0.2),
                heard(86, 0.5, 0.55, onset: 0.55, amplitude: 0.5),
                heard(60, 1.2, 1.8, onset: 0.9),
                heard(72, 1.2, 1.25, onset: 0.7, amplitude: 0.2),
            ], levels: KeyLevels(samples))
        XCTAssertEqual(notes.map(\.pitch), [84, 60])
    }

    /// A note lasts as long as its string sounds, not as long as the model follows it.
    func testANoteLastsAsLongAsItSounds() {
        let samples = sound(seconds: 2.5, tones: [(79, 0.5, 1.5, 0.3, 0)])
        let notes = NoteCleanup.sustained([Note(start: 0.5, end: 0.7, pitch: 79, amplitude: 0.6)], levels: KeyLevels(samples))
        XCTAssertEqual(notes[0].end, 1.45, accuracy: 0.1)
    }

    /// Left-hand chords that reach above middle C stay in the left hand when a melody is played over them.
    func testChordsUnderAMelodyStayInTheLeftHand() {
        var notes: [QuantizedNote] = []
        for bar in 0..<2 {
            let start = bar * 12
            notes.append(QuantizedNote(start: start, duration: 2, pitch: 39))
            notes.append(QuantizedNote(start: start + 2, duration: 8, pitch: 79))
            notes += [55, 63, 67].map { QuantizedNote(start: start + 4, duration: 2, pitch: $0) }
            notes += [56, 62, 68, 77].map { QuantizedNote(start: start + 8, duration: 2, pitch: $0) }
        }
        let splits = Hands.splits(notes, home: 60)
        let right = Set(notes.filter { $0.pitch >= splits[$0.start]! }.map(\.pitch))
        XCTAssertEqual(right, [77, 79])
    }

    /// With nothing too wide for a hand, the split stays where the settings put it.
    func testTheSplitStaysHomeWithoutAReason() {
        let notes = [48, 60, 62, 55, 64].enumerated().map { QuantizedNote(start: $0 * 4, duration: 4, pitch: $1) }
        XCTAssertEqual(Set(Hands.splits(notes, home: 60).values), [60])
    }

    /// A two-note chord under a melody note that is still held goes to the left hand: on its own it could
    /// be either hand's.
    func testAHeldMelodyNoteKeepsTheRightHandUp() {
        var notes = [QuantizedNote(start: 0, duration: 2, pitch: 39), QuantizedNote(start: 0, duration: 10, pitch: 79)]
        for start in [2, 4, 6] { notes += [60, 64].map { QuantizedNote(start: start, duration: 2, pitch: $0) } }
        let splits = Hands.splits(notes, home: 60)
        XCTAssertEqual(Set(notes.filter { $0.pitch >= splits[$0.start]! }.map(\.pitch)), [79])
    }

    /// The hands of a chord are seldom exactly together. The notes are still one chord on one step.
    func testNotesStruckTogetherAreWrittenTogether() {
        let times = [(0.0, 48), (0.0, 72), (0.56, 48), (0.65, 72), (1.0, 48), (1.0, 72)]
        let notes = times.map { Note(start: $0.0, end: $0.0 + 0.3, pitch: $0.1, amplitude: 0.5) }
        // Sixteenths of 0.25 s: 0.56 s and 0.65 s round to different steps on their own.
        XCTAssertEqual(Quantizer.quantize(notes, bpm: 60).map(\.start), [0, 0, 2, 2, 4, 4])
    }

    /// Beats measured in bars of three eighths, written in 12/8: the first bass note starts a bar, and the
    /// melody note before it is an upbeat in a bar of its own. Played a little early, it is still the first beat.
    func testTheFirstBassNoteStartsABar() {
        let track = BeatTrack(beats: (0..<30).map { Double($0) * 0.5 }, bars: stride(from: 0.0, to: 15, by: 1.5).map { $0 })
        let notes = [(0.1, 70), (1.3, 39), (1.5, 79), (2.0, 63), (4.5, 39)]
            .map { Note(start: $0.0, end: $0.0 + 0.4, pitch: $0.1, amplitude: 0.5) }
        let written = Quantizer.quantize(notes, track: track, unitsPerBeat: 2, unitsPerBar: 24)
        XCTAssertEqual(written.map(\.start), [18, 24, 24, 26, 36])
        // Without the written bar, the bar before the first note is the first one.
        XCTAssertEqual(Quantizer.quantize(notes, track: track, unitsPerBeat: 2).map(\.start).first, 0)
    }

    /// A bass note with a chord far above it, under a melody: bass and chord are the left hand's.
    func testTheLeftHandKeepsItsBassNote() {
        let notes = [39, 51, 55, 58, 63, 75].map { QuantizedNote(start: 0, duration: 4, pitch: $0) }
        XCTAssertEqual(notes.filter { $0.pitch >= Hands.splits(notes, home: 60)[0]! }.map(\.pitch), [75])
    }

    /// A sixteenth between two eighths is written only when the note is clearly there.
    func testANoteHasToBeClearlyOffTheBeat() {
        func starts(_ time: Double) -> [Int] {
            let notes = [0, time, 2].map { Note(start: $0, end: $0 + 0.2, pitch: 60, amplitude: 0.5) }
            return Quantizer.quantize(notes, bpm: 60).map(\.start)
        }
        XCTAssertEqual(starts(0.75), [0, 3, 8])
        XCTAssertEqual(starts(0.65), [0, 2, 8])  // nearer the third sixteenth, but not clearly on it
        XCTAssertEqual(starts(0.85), [0, 4, 8])
    }
}
