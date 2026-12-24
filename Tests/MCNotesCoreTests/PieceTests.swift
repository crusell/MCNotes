import XCTest
@testable import MCNotesCore

final class PieceTests: XCTestCase {
    /// Quarter notes at 120 bpm, starting at 0.3 s.
    func played(_ pitches: [Int]) -> [Note] {
        pitches.enumerated().map { Note(start: 0.3 + Double($0) * 0.5, end: 0.75 + Double($0) * 0.5, pitch: $1, amplitude: 0.8) }
    }

    func assertSortedAndValid(_ piece: Piece, line: UInt = #line) {
        let keys = piece.notes.map { [$0.start, $0.pitch] }
        XCTAssertEqual(keys, keys.sorted { ($0[0], $0[1]) < ($1[0], $1[1]) }, line: line)
        for note in piece.notes {
            XCTAssertTrue(Piece.pitchRange.contains(note.pitch), line: line)
            XCTAssertGreaterThanOrEqual(note.start, 0, line: line)
            XCTAssertGreaterThanOrEqual(note.duration, 1, line: line)
        }
    }

    func testEditingKeepsNotesSortedAndValid() {
        var piece = Piece(title: "Test")
        let e = piece.add(pitch: 64, start: 4, duration: 4, hand: .right)
        let c = piece.add(pitch: 60, start: 0, duration: 4, hand: .right)
        let g = piece.add(pitch: 67, start: 4, duration: 4, hand: .right)
        XCTAssertEqual(piece.notes.map(\.id), [c, e, g])

        piece.move(e, toStart: 8)
        XCTAssertEqual(piece.notes.map(\.id), [c, g, e])
        piece.setPitch(c, to: 72)
        piece.move(c, toStart: 8)
        XCTAssertEqual(piece.notes.map(\.id), [g, e, c])
        assertSortedAndValid(piece)

        piece.move(g, toStart: -5)
        piece.setPitch(g, to: 200)
        piece.setDuration(g, to: 0)
        piece.setHand(g, to: .left)
        piece.setSpelling(e, to: -1)
        let note = piece.notes.first { $0.id == g }!
        XCTAssertEqual([note.start, note.pitch, note.duration], [0, 108, 1])
        XCTAssertEqual(note.hand, .left)
        XCTAssertEqual(piece.notes.first { $0.id == e }?.spelling, -1)
        assertSortedAndValid(piece)

        piece.remove(e)
        piece.remove(UUID())
        XCTAssertEqual(piece.notes.count, 2)

        piece.notes = [PieceNote(pitch: 60, start: 8, duration: 2, hand: .right), PieceNote(pitch: 0, start: 0, duration: 2, hand: .left)]
        XCTAssertEqual(piece.notes.map(\.pitch), [21, 60])
    }

    func testPieceSurvivesCoding() throws {
        var piece = Piece(title: "Coded", bpm: 96, time: TimeSignature(beats: 6, beatUnit: 8), fifths: -2)
        piece.add(pitch: 70, start: 3, duration: 5, hand: .right)
        XCTAssertEqual(try JSONDecoder().decode(Piece.self, from: JSONEncoder().encode(piece)), piece)
    }

    func testDecodingRepairsBadFiles() throws {
        let json = """
            {"title":"Bad","bpm":0,"fifths":12,"time":{"beats":0,"beatUnit":0},"notes":[
            {"id":"00000000-0000-0000-0000-000000000001","pitch":60,"start":8,"duration":4,"hand":"right"},
            {"id":"00000000-0000-0000-0000-000000000002","pitch":200,"start":-16,"duration":0,"hand":"left"}]}
            """
        let piece = try JSONDecoder().decode(Piece.self, from: Data(json.utf8))
        XCTAssertEqual(piece.bpm, 20)
        XCTAssertEqual(piece.fifths, 7)
        XCTAssertEqual(piece.time, TimeSignature(beats: 1, beatUnit: 4))
        XCTAssertEqual(piece.notes.map(\.pitch), [108, 60])
        assertSortedAndValid(piece)
        XCTAssertEqual(piece.barCount, 3)
        XCTAssertFalse(piece.musicXML().isEmpty)
        XCTAssertFalse(piece.midi().isEmpty)
    }

    func testPieceFromScale() {
        let scale = [60, 62, 64, 65, 67, 69, 71, 72]
        let piece = Transcriber.piece(from: played(scale) + played([48]), settings: TranscriptionSettings(), title: "Scale")
        XCTAssertEqual(piece.title, "Scale")
        XCTAssertEqual(piece.fifths, 0)
        XCTAssertEqual(piece.barCount, 2)
        let right = piece.notes.filter { $0.hand == .right }
        XCTAssertEqual(right.map(\.pitch), scale)
        XCTAssertEqual(right.map(\.start), [0, 4, 8, 12, 16, 20, 24, 28])
        XCTAssertEqual(Set(right.map(\.duration)), [4])
        XCTAssertEqual(piece.notes.filter { $0.hand == .left }.map(\.pitch), [48])
    }

    func testShortestNoteSetsTheGrid() {
        // A sixteenth late and a sixteenth long: both snap to eighths. The first lasts until the second.
        let note = Note(start: 0, end: 0.5, pitch: 60, amplitude: 0.8)
        let late = Note(start: 0.63, end: 0.74, pitch: 62, amplitude: 0.8)
        let piece = Transcriber.piece(from: [note, late], settings: TranscriptionSettings(shortestNote: 2), title: "")
        XCTAssertEqual(piece.notes.map(\.start), [0, 6])
        XCTAssertEqual(piece.notes.map(\.duration), [6, 2])
    }

    func testUnitsPerSecond() {
        XCTAssertEqual(Piece(title: "", bpm: 120).unitsPerSecond, 8)
        XCTAssertEqual(Piece(title: "", bpm: 90).unitsPerSecond, 6)
    }

    func testThreeFourBarCount() {
        let settings = TranscriptionSettings(time: TimeSignature(beats: 3, beatUnit: 4))
        let piece = Transcriber.piece(from: played([60, 62, 64, 65, 67, 69, 71]), settings: settings, title: "Waltz")
        XCTAssertEqual(piece.unitsPerBar, 12)
        XCTAssertEqual(piece.barCount, 3)  // seven quarters
        XCTAssertEqual(TimeSignature(beats: 6, beatUnit: 8).unitsPerBar, 12)
        XCTAssertEqual(TimeSignature(beats: 2, beatUnit: 4).unitsPerBar, 8)
        XCTAssertEqual(Piece(title: "Empty").barCount, 1)
    }

    func testDetectsKey() {
        let gMajor = Transcriber.piece(from: played([67, 69, 71, 72, 74, 76, 78, 79]), settings: TranscriptionSettings(), title: "")
        XCTAssertEqual(gMajor.fifths, 1)
        let fMajor = Transcriber.piece(from: played([65, 67, 69, 70, 72, 74, 76, 77]), settings: TranscriptionSettings(), title: "")
        XCTAssertEqual(fMajor.fifths, -1)
        let named = Transcriber.piece(from: played([67, 69, 71]), settings: TranscriptionSettings(fifths: 3), title: "")
        XCTAssertEqual(named.fifths, 3)
    }

    func testPitchNames() {
        XCTAssertEqual(Piece.pitchName(76, fifths: 0, spelling: nil), "E5")
        XCTAssertEqual(Piece.pitchName(66, fifths: 0, spelling: nil), "F♯4")
        XCTAssertEqual(Piece.pitchName(66, fifths: -3, spelling: nil), "G♭4")
        XCTAssertEqual(Piece.pitchName(70, fifths: 1, spelling: -1), "B♭4")
        XCTAssertEqual(Piece.pitchName(60, fifths: 0, spelling: nil), "C4")
        XCTAssertEqual(Piece.pitchName(59, fifths: -7, spelling: nil), "C♭4")
        XCTAssertEqual(Piece.pitchName(65, fifths: 6, spelling: nil), "E♯4")
        XCTAssertEqual(Piece.pitchName(65, fifths: 6, spelling: 0), "F4")
    }

    func testSpellingAndKey() {
        let sharp = Piece.spelling(66, fifths: 1, spelling: nil)
        XCTAssertEqual([sharp.letter, sharp.alter, sharp.octave], [3, 1, 4], "F sharp 4")
        let flat = Piece.spelling(70, fifths: 0, spelling: -1)
        XCTAssertEqual([flat.letter, flat.alter, flat.octave], [6, -1, 4], "B flat 4")
        // G major: F sharp is in the key, F is not.
        XCTAssertTrue(Piece.isInKey(66, fifths: 1))
        XCTAssertFalse(Piece.isInKey(65, fifths: 1))
        XCTAssertEqual((60..<72).filter { Piece.isInKey($0, fifths: -2) }, [60, 62, 63, 65, 67, 69, 70], "B flat major")
    }

    func testMusicXMLWithTieOverBarline() throws {
        // 3/4 in G major. Right hand: F sharp, a half note from beat 3 over the barline. Left hand: a dotted half D.
        var piece = Piece(title: "Tie & <more>", bpm: 90, time: TimeSignature(beats: 3, beatUnit: 4), fifths: 1)
        piece.add(pitch: 66, start: 8, duration: 8, hand: .right)
        piece.add(pitch: 50, start: 0, duration: 12, hand: .left)
        let document = try XMLDocument(xmlString: piece.musicXML())

        func texts(_ path: String) throws -> [String] { try document.nodes(forXPath: path).compactMap(\.stringValue) }
        XCTAssertEqual(try texts("//work-title"), ["Tie & <more>"])
        XCTAssertEqual(try texts("//key/fifths"), ["1"])
        XCTAssertEqual(try texts("//time/beats | //time/beat-type"), ["3", "4"])
        XCTAssertEqual(try texts("//per-minute"), ["90"])
        XCTAssertEqual(try document.nodes(forXPath: "//measure").count, 2)

        // The tied note: a quarter in bar 1, a quarter in bar 2, both F sharp on the upper staff.
        XCTAssertEqual(try texts("//measure[@number='1']/note[tie/@type='start']/pitch/step"), ["F"])
        XCTAssertEqual(try texts("//measure[@number='1']/note[tie/@type='start']/pitch/alter"), ["1"])
        XCTAssertEqual(try texts("//measure[@number='2']/note[tie/@type='stop']/staff"), ["1"])
        XCTAssertEqual(try texts("//note[tie]/duration"), ["4", "4"])
        XCTAssertEqual(try document.nodes(forXPath: "//tied").count, 2)

        // Left hand on the lower staff, as one dotted half; rests fill the rest.
        XCTAssertEqual(try texts("//note[pitch/step='D']/staff"), ["2"])
        XCTAssertEqual(try texts("//note[pitch/step='D']/type"), ["half"])
        XCTAssertEqual(try document.nodes(forXPath: "//note[pitch/step='D']/dot").count, 1)
        for bar in 1...2 {
            for staff in 1...2 {
                let durations = try texts("//measure[@number='\(bar)']/note[staff='\(staff)']/duration").compactMap(Int.init)
                XCTAssertEqual(durations.reduce(0, +), 12, "bar \(bar) staff \(staff)")
            }
        }
        XCTAssertGreaterThan(try document.nodes(forXPath: "//note[rest]").count, 0)
    }

    func testSixEightSplitsAtTheBeat() {
        // A half note from the third eighth crosses the middle of the bar: eighth tied to dotted quarter.
        let bars = MusicXML.bars([QuantizedNote(start: 4, duration: 8, pitch: 60)], barCount: 1, unitsPerBar: 12, group: 6)
        XCTAssertEqual(bars[0].map { MusicXML.values[$0.value].steps }, [4, 2, 6])
        XCTAssertEqual(bars[0].map(\.tieStart), [false, true, false])
        // A note that fills the bar stays whole.
        let full = MusicXML.bars([QuantizedNote(start: 0, duration: 12, pitch: 60)], barCount: 1, unitsPerBar: 12, group: 6)
        XCTAssertEqual(full[0].map { MusicXML.values[$0.value].steps }, [12])
    }

    func testValuesFollowTheMeter() {
        func steps(_ bars: [[MusicXML.Segment]]) -> [Int] { bars[0].map { MusicXML.values[$0.value].steps } }
        // 3/4: a half note from beat 2 is one half note.
        let waltz = MusicXML.bars([QuantizedNote(start: 4, duration: 8, pitch: 48)], barCount: 1, unitsPerBar: 12)
        XCTAssertEqual(steps(waltz), [4, 8])
        XCTAssertEqual(waltz[0].map(\.tieStart), [false, false])
        // 6/8: a quarter from the second eighth of the beat is one quarter.
        let jig = MusicXML.bars([QuantizedNote(start: 2, duration: 4, pitch: 60)], barCount: 1, unitsPerBar: 12, group: 6)
        XCTAssertEqual(steps(jig), [2, 4, 6])
        // 4/4 keeps its rule: no half note from beat 2, but a dotted quarter tied to an eighth.
        let common = MusicXML.bars([QuantizedNote(start: 4, duration: 8, pitch: 60)], barCount: 1)
        XCTAssertEqual(steps(common), [4, 6, 2, 4])
        XCTAssertEqual(common[0].map(\.tieStart), [false, true, false, false])
    }

    func testMIDIUsesWrittenNotes() {
        var piece = Piece(title: "", bpm: 60)
        piece.add(pitch: 60, start: 4, duration: 4, hand: .right)
        let expected = MIDIWriter.data(notes: [Note(start: 1, end: 2, pitch: 60, amplitude: 0.7)], bpm: 60)
        XCTAssertEqual(piece.midi(), expected)
    }
}
