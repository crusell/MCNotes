import CoreGraphics
import XCTest
@testable import MCNotesCore

final class ScoreLayoutTests: XCTestCase {
    let style = ScoreStyle(staffSpace: 8)

    func note(_ pitch: Int, _ start: Int, _ duration: Int, _ hand: Hand = .right) -> PieceNote {
        PieceNote(pitch: pitch, start: start, duration: duration, hand: hand)
    }

    func layout(_ notes: [PieceNote], time: TimeSignature = TimeSignature(), fifths: Int = 0, barsPerSystem: Int = 2,
                style: ScoreStyle? = nil, barRange: Range<Int>? = nil) -> ScoreLayout {
        ScoreLayout(
            piece: Piece(title: "Test", time: time, fifths: fifths, notes: notes), width: 400,
            barsPerSystem: barsPerSystem, style: style ?? self.style, barRange: barRange)
    }

    func glyphs(_ layout: ScoreLayout, _ glyph: Glyph) -> [CGPoint] {
        layout.systems.flatMap(\.items).compactMap {
            if case .glyph(glyph.codePoint, let at, _, _, _) = $0 { return at }
            return nil
        }
    }

    func noteheads(_ layout: ScoreLayout) -> [(note: PieceNote.ID, at: CGPoint)] {
        layout.systems.flatMap(\.items).compactMap {
            if case .notehead(_, let at, _, let note, _) = $0 { return (note, at) }
            return nil
        }
    }

    func testBarAndSystemCounts() {
        // Five bars of quarter notes, two bars per system: 2 + 2 + 1.
        let five = layout((0..<20).map { note(60 + $0 % 5, $0 * 4, 4) })
        XCTAssertEqual(five.systems.map(\.bars), [0..<2, 2..<4, 4..<5])
        XCTAssertEqual(five.units, 0..<80)
        XCTAssertEqual(five.size.width, 400)
        XCTAssertEqual(five.size.height, five.systems.reduce(0) { $0 + $1.frame.height }, accuracy: 0.001)
        XCTAssertEqual(five.systems[1].frame.minY, five.systems[0].frame.maxY, accuracy: 0.001)

        XCTAssertEqual(layout([], barsPerSystem: 4).systems.map(\.bars), [0..<1])
        XCTAssertEqual(layout([], barRange: 0..<2).systems.map(\.bars), [0..<2], "empty bars past the end")
        XCTAssertEqual(layout((0..<20).map { note(60, $0 * 4, 4) }, barRange: 1..<3).systems.map(\.bars), [1..<3])
        XCTAssertEqual(layout([note(60, 0, 12)], time: TimeSignature(beats: 3, beatUnit: 4)).systems.map(\.bars), [0..<1])

        // A grand staff has ten staff lines, a single staff five.
        func staffLines(_ layout: ScoreLayout) -> Int {
            layout.systems[0].items.filter { if case .line(_, _, _, .staff, _, _) = $0 { return true } else { return false } }.count
        }
        XCTAssertEqual(staffLines(five), 10)
        XCTAssertEqual(staffLines(layout([], style: ScoreStyle(staffSpace: 5, singleStaff: true))), 5)
    }

    func testNoteAcrossBarlineIsSplitAndTied() {
        // A half note from beat 4: a quarter in bar 1 tied to a quarter in bar 2.
        let long = note(67, 12, 8)
        let bars = ScoreLayout.chords([long], barCount: 2, time: TimeSignature())
        let parts = bars.joined().filter { !$0.isRest }
        XCTAssertEqual(parts.map(\.start), [12, 16])
        XCTAssertEqual(parts.map(\.length), [4, 4])
        XCTAssertEqual(parts.map(\.tieStart), [true, false])
        XCTAssertEqual(parts.map(\.tieStop), [false, true])
        XCTAssertEqual(parts.map { $0.notes.map(\.id) }, [[long.id], [long.id]])

        let drawn = layout([long])
        XCTAssertEqual(noteheads(drawn).map(\.note), [long.id, long.id])
        let ties = drawn.systems[0].items.filter { if case .path(_, long.id, _) = $0 { return true } else { return false } }
        XCTAssertEqual(ties.count, 1)
        // The frame is that of the first part.
        XCTAssertEqual(drawn.frame(of: long.id)!.rect.minX, noteheads(drawn)[0].at.x, accuracy: 0.001)

        // Over a system break the tie is drawn in two halves.
        let broken = layout([long], barsPerSystem: 1)
        XCTAssertEqual(broken.systems.map { $0.items.filter { if case .path = $0 { return true } else { return false } }.count }, [1, 1])
    }

    func testRestsFillEveryBarExactly() {
        let notes = [note(60, 2, 3), note(64, 7, 1), note(67, 22, 13), note(48, 9, 30, .left), note(72, 61, 1)]
        let times = [TimeSignature(), TimeSignature(beats: 3, beatUnit: 4), TimeSignature(beats: 2, beatUnit: 4), TimeSignature(beats: 6, beatUnit: 8)]
        for time in times {
            for hand in [Hand.right, .left] {
                let barCount = time.barCount(end: 62)
                let bars = ScoreLayout.chords(notes.filter { $0.hand == hand }, barCount: barCount, time: time)
                XCTAssertEqual(bars.count, barCount)
                for (bar, chords) in bars.enumerated() {
                    XCTAssertEqual(chords.reduce(0) { $0 + $1.length }, time.unitsPerBar, "\(time) \(hand) bar \(bar)")
                    XCTAssertEqual(chords.first?.start, bar * time.unitsPerBar)
                    for (a, b) in zip(chords, chords.dropFirst()) { XCTAssertEqual(a.start + a.length, b.start) }
                }
            }
        }

        // An empty bar is drawn as one whole rest, in every time signature; after a quarter note comes a dotted half rest.
        XCTAssertEqual(glyphs(layout([], time: times[1], barRange: 0..<2), .restWhole).count, 4)
        let quarter = layout([note(72, 0, 4)])
        XCTAssertEqual(glyphs(quarter, .restWhole).count, 1, "the left hand")
        XCTAssertEqual(glyphs(quarter, .restHalf).count, 1)
        XCTAssertEqual(glyphs(quarter, .augmentationDot).count, 1)
    }

    func testAccidentalIsRememberedWithinABar() {
        // F sharp twice, F natural, then F sharp in the next bar: sharp, nothing, natural, sharp.
        let drawn = layout([note(66, 0, 4), note(66, 4, 4), note(65, 8, 4), note(65, 12, 4), note(66, 16, 4)])
        XCTAssertEqual(glyphs(drawn, .accidentalSharp).count, 2)
        XCTAssertEqual(glyphs(drawn, .accidentalNatural).count, 1)

        // In G major the F sharp is in the key signature (one sign per staff); an F natural needs a sign.
        let inKey = layout([note(66, 0, 4), note(65, 4, 4), note(66, 8, 4)], fifths: 1)
        XCTAssertEqual(glyphs(inKey, .accidentalSharp).count, 2 + 1)
        XCTAssertEqual(glyphs(inKey, .accidentalNatural).count, 1)

        // The same letter in another octave has its own memory.
        XCTAssertEqual(glyphs(layout([note(66, 0, 4), note(78, 4, 4)]), .accidentalSharp).count, 2)
    }

    func testPositionIsMonotonicWithinASystem() {
        let drawn = layout((0..<32).map { note(60 + $0 % 7, $0 * 2, 2) } + [note(48, 0, 16, .left), note(43, 19, 5, .left)])
        var last = (system: -1, x: 0.0)
        for step in 0...(64 * 4) {
            let position = drawn.position(ofUnit: Double(step) / 4)!
            XCTAssertGreaterThanOrEqual(position.system, last.system)
            if position.system == last.system { XCTAssertGreaterThanOrEqual(position.x, last.x, "unit \(Double(step) / 4)") }
            last = position
        }
        XCTAssertEqual(last.system, 1)
        XCTAssertNil(drawn.position(ofUnit: -0.5))
        XCTAssertNil(drawn.position(ofUnit: 64.5))

        // A note is at the centre of its head.
        let third = drawn.frame(of: Piece(title: "", notes: [note(60, 0, 1)]).notes[0].id)
        XCTAssertNil(third)
        let piece = Piece(title: "", notes: [note(60, 0, 4), note(62, 4, 4)])
        let two = ScoreLayout(piece: piece, width: 400, barsPerSystem: 2, style: style)
        XCTAssertEqual(two.position(ofUnit: 4)!.x, two.frame(of: piece.notes[1].id)!.rect.midX, accuracy: 0.001)
    }

    func testHitReturnsTheNoteUnderItsFrame() {
        let notes = (0..<16).map { note(60 + ($0 * 5) % 12, $0 * 4, 4) } + (0..<8).map { note(40 + $0, $0 * 8, 8, .left) }
        let drawn = layout(notes)
        for note in notes {
            let frame = drawn.frame(of: note.id)!
            XCTAssertEqual(drawn.hit(CGPoint(x: frame.rect.midX, y: frame.rect.midY), inSystem: frame.system), .note(note.id))
            XCTAssertEqual(drawn.hand(of: note.id), note.hand)
        }
        XCTAssertNil(drawn.hit(.zero, inSystem: 9))

        // A staff space and a half above a head: the note with the usual reach, the staff with a short one.
        let head = drawn.frame(of: notes[0].id)!
        let above = CGPoint(x: head.rect.midX, y: head.rect.midY - 1.5 * style.staffSpace)
        XCTAssertEqual(drawn.hit(above, inSystem: head.system), .note(notes[0].id))
        XCTAssertEqual(drawn.hit(above, inSystem: head.system, reach: 0.75), .staff(unit: 0, pitch: 65, hand: .right))

        // Away from the notes: the staff position. The top line of the treble staff is F5, of the bass staff A3.
        let empty = layout([], fifths: 1, barRange: 0..<2)
        let system = empty.systems[0]
        let x = empty.position(ofUnit: 8)!.x
        XCTAssertEqual(empty.hit(CGPoint(x: x, y: system.staffTops[0]), inSystem: 0), .staff(unit: 8, pitch: 78, hand: .right), "F sharp in G major")
        XCTAssertEqual(empty.hit(CGPoint(x: x, y: system.staffTops[0] + 4), inSystem: 0), .staff(unit: 8, pitch: 76, hand: .right))
        XCTAssertEqual(empty.hit(CGPoint(x: x, y: system.staffTops[1]), inSystem: 0), .staff(unit: 8, pitch: 57, hand: .left))
        XCTAssertEqual(empty.point(pitch: 76, unit: 8)!.point.y, system.staffTops[0] + 4, accuracy: 0.001)
    }

    func testSecondInAChordMovesOneNotehead() {
        let c = note(60, 0, 4), d = note(62, 0, 4), g = note(67, 0, 4)
        let heads = noteheads(layout([c, d, g]))
        let x = Dictionary(uniqueKeysWithValues: heads.map { ($0.note, $0.at.x) })
        XCTAssertEqual(x[c.id]!, x[g.id]!, accuracy: 0.001)
        XCTAssertGreaterThan(abs(x[d.id]! - x[c.id]!), 4, "D moves to the other side of the stem")

        // A third does not.
        let third = noteheads(layout([note(60, 0, 4), note(64, 0, 4)]))
        XCTAssertEqual(third[0].at.x, third[1].at.x, accuracy: 0.001)
    }

    func testBeamsFlagsAndDots() {
        func paths(_ layout: ScoreLayout) -> Int {
            layout.systems.flatMap(\.items).filter { if case .path = $0 { return true } else { return false } }.count
        }
        // Two eighths in a beat share one beam; an eighth alone has a flag.
        XCTAssertEqual(paths(layout([note(72, 0, 2), note(74, 2, 2)])), 1)
        let alone = layout([note(72, 0, 2)])
        XCTAssertEqual(paths(alone), 0)
        XCTAssertEqual(glyphs(alone, .flag8thDown).count, 1)
        XCTAssertEqual(glyphs(layout([note(60, 0, 1)]), .flag16thUp).count, 1)
        // Four sixteenths: two beams.
        XCTAssertEqual(paths(layout((0..<4).map { note(72, $0, 1) })), 4)
        // A dotted quarter has a dot.
        XCTAssertEqual(glyphs(layout([note(72, 0, 6), note(72, 6, 2), note(72, 8, 8)]), .augmentationDot).count, 1)
        // Notes far above the staff get ledger lines and more room.
        let high = layout([note(96, 0, 4)])
        XCTAssertGreaterThan(high.systems[0].staffTops[0], layout([note(72, 0, 4)]).systems[0].staffTops[0])
    }

    func testFinalBarlineEndsTheLastBarOfThePiece() {
        func lines(_ layout: ScoreLayout, _ kind: ScoreLineKind) -> [(x: Double, width: Double)] {
            layout.systems[0].items.compactMap {
                if case .line(let from, let to, let width, kind, _, _) = $0, from.x == to.x { return (Double(from.x), width) }
                return nil
            }
        }
        // One bar of music in a layout of two bars: the piece ends after bar 1, the empty bar 2 ends with a plain line.
        let one = layout([note(72, 0, 16)], barRange: 0..<2)
        let ends = one.position(ofUnit: 16)!.x, last = one.position(ofUnit: 32)!.x
        let thick = lines(one, .stem).filter { $0.width > 2 }
        XCTAssertEqual(thick.count, 1)
        XCTAssertLessThan(thick[0].x, (ends + last) / 2, "the final barline is after bar 1")
        XCTAssertGreaterThan(thick[0].x, one.position(ofUnit: 0)!.x)
        XCTAssertEqual(lines(one, .barline).filter { $0.x > last }.count, 1, "bar 2 ends with one thin line")

        var unfinished = style
        unfinished.showFinalBarline = false
        XCTAssertTrue(lines(layout([note(72, 0, 16)], style: unfinished), .stem).filter { $0.width > 2 }.isEmpty)
    }

    func testNotesOfASystem() {
        // Three bars, two per system. A note tied over the system break belongs to the system it starts on.
        let a = note(72, 0, 16), b = note(74, 16, 32), c = note(48, 40, 8, .left)
        let three = layout([a, b, c])
        XCTAssertEqual(three.notes(inSystem: 0).map(\.id), [a.id, b.id])
        XCTAssertEqual(three.notes(inSystem: 1).map(\.id), [c.id])
        XCTAssertTrue(three.notes(inSystem: 2).isEmpty)
        XCTAssertNotEqual(three.id, layout([a, b, c]).id)
    }

    func testMetricsTableMatchesTheBundledFont() throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../App/MCNotes/Resources/Fonts/bravura_metadata.json")
        XCTAssertEqual(GlyphMetrics(smuflMetadata: try Data(contentsOf: file)), .bravura)
    }
}
