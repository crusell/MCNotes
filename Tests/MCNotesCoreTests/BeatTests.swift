import XCTest
@testable import MCNotesCore

final class BeatTests: XCTestCase {
    private func note(_ start: Double, _ length: Double = 0.4, _ pitch: Int = 60) -> Note {
        Note(start: start, end: start + length, pitch: pitch, amplitude: 0.5)
    }

    /// Playing that slows down: every note is on a beat, and the beats get longer.
    func testNotesFollowBeatsThatSlowDown() {
        let beats = [1.0, 1.5, 2.05, 2.65, 3.3, 4.0]
        let track = BeatTrack(beats: beats)
        let notes = beats.dropLast().map { note($0, 0.3) }
        let written = Quantizer.quantize(notes, track: track, unitsPerBeat: 4)
        XCTAssertEqual(written.map(\.start), [0, 4, 8, 12, 16])
        // At the tempo of the first beat, the last note would be written a sixteenth late.
        XCTAssertNotEqual(Quantizer.quantize(notes, bpm: 120).map(\.start), written.map(\.start))
    }

    func testNotesBetweenBeats() {
        let track = BeatTrack(beats: [0, 1, 2, 3])
        let written = Quantizer.quantize([note(0), note(0.5), note(1.25), note(2.75, 0.25)], track: track, unitsPerBeat: 4)
        XCTAssertEqual(written.map(\.start), [0, 2, 5, 11])
        XCTAssertEqual(written.map(\.duration), [2, 2, 2, 1])
    }

    /// The tracked beat can be an eighth (compound time) or a half note.
    func testWhatABeatIsWorth() {
        let track = BeatTrack(beats: [0, 0.5, 1, 1.5])
        let notes = [note(0, 0.5), note(0.5, 0.5), note(1, 0.5)]
        XCTAssertEqual(Quantizer.quantize(notes, track: track, unitsPerBeat: 2).map(\.start), [0, 2, 4])
        XCTAssertEqual(Quantizer.quantize(notes, track: track, unitsPerBeat: 8).map(\.start), [0, 8, 16])
        XCTAssertEqual(Quantizer.quantize(notes, track: track, unitsPerBeat: 2).map(\.duration), [2, 2, 2])
    }

    /// The piece starts at the bar line before the first note, not at the note: an upbeat stays an upbeat.
    func testStartsAtTheBarBeforeTheFirstNote() {
        let track = BeatTrack(beats: [0, 0.5, 1, 1.5, 2, 2.5, 3, 3.5], bars: [0.5, 2.5])
        let written = Quantizer.quantize([note(2), note(2.5), note(3)], track: track, unitsPerBeat: 4)
        // Bar lines at 0.5 and 2.5: the first note is the last beat of the bar that starts at 0.5.
        XCTAssertEqual(written.map(\.start), [12, 16, 20])
    }

    func testWithoutBarsTheFirstNotesBeatIsBeatOne() {
        let track = BeatTrack(beats: [0, 0.5, 1, 1.5, 2])
        let written = Quantizer.quantize([note(1.25, 0.25), note(1.5)], track: track, unitsPerBeat: 4)
        XCTAssertEqual(written.map(\.start), [2, 4])
    }

    /// Notes before the first and after the last tracked beat go on at the nearest beat's length.
    func testOutsideTheTrackedBeats() {
        let track = BeatTrack(beats: [1, 1.5, 2])
        let written = Quantizer.quantize([note(0.5), note(1), note(2.5), note(3.0)], track: track, unitsPerBeat: 4)
        XCTAssertEqual(written.map(\.start), [0, 4, 16, 20])
    }

    func testTempoOfATrack() {
        XCTAssertEqual(BeatTrack(beats: [0, 0.5, 1, 1.5]).quarterBPM(unitsPerBeat: 4), 120, accuracy: 0.01)
        XCTAssertEqual(BeatTrack(beats: [0, 0.5, 1, 1.5]).quarterBPM(unitsPerBeat: 2), 60, accuracy: 0.01)
    }

    func testPieceUsesTheTrack() {
        let beats = [1.0, 1.5, 2.05, 2.65, 3.3, 4.0]
        var settings = TranscriptionSettings(bpm: 90)
        settings.beatTrack = BeatTrack(beats: beats)
        let piece = Transcriber.piece(from: beats.dropLast().map { note($0, 0.3, 72) }, settings: settings, title: "t")
        XCTAssertEqual(piece.notes.map(\.start), [0, 4, 8, 12, 16])
        XCTAssertEqual(piece.bpm, 100, accuracy: 0.5)
        settings.followsBeats = false
        XCTAssertEqual(Transcriber.piece(from: [note(1), note(2)], settings: settings, title: "t").bpm, 90)
    }

    func testOldSettingsStillRead() throws {
        let old = #"{"bpm":100,"time":{"beats":3,"beatUnit":4},"shortestNote":2,"splitPitch":60,"filter":true}"#
        let settings = try JSONDecoder().decode(TranscriptionSettings.self, from: Data(old.utf8))
        XCTAssertNil(settings.beatTrack)
        XCTAssertTrue(settings.followsBeats)
    }

    /// Every metre on offer writes bars that are full, in the score and in MusicXML.
    func testEveryTimeSignatureFillsItsBars() {
        for time in TimeSignature.choices {
            let bar = time.unitsPerBar
            let notes = [0, 3, bar - 1, bar, bar + 5, 2 * bar + 1].map { QuantizedNote(start: $0, duration: bar - 1, pitch: 64) }
            let bars = MusicXML.bars(notes, barCount: 4, unitsPerBar: bar, group: time.unitsPerGroup)
            for segments in bars {
                XCTAssertEqual(segments.map { MusicXML.values[$0.value].steps }.reduce(0, +), bar, "\(time)")
            }
            let piece = Piece(title: "t", time: time, notes: notes.map { PieceNote(pitch: $0.pitch, start: $0.start, duration: $0.duration, hand: .right) })
            XCTAssertEqual(piece.barCount, 3, "\(time)")
            XCTAssertFalse(piece.musicXML().isEmpty)
        }
        XCTAssertTrue(TimeSignature.choices.contains(TimeSignature(beats: 12, beatUnit: 8)))
    }
}
