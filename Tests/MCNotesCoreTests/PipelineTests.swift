import XCTest
@testable import MCNotesCore

final class PipelineTests: XCTestCase {
    /// Two bars at 120 bpm: C major scale in quarters (right hand), C3 then G2 whole notes (left hand).
    func testTranscribesSynthesizedPiano() throws {
        let scale: [UInt8] = [60, 62, 64, 65, 67, 69, 71, 72]
        var played = scale.enumerated().map { PlayedNote(pitch: $1, start: 0.3 + Double($0) * 0.5, duration: 0.45) }
        played.append(PlayedNote(pitch: 48, start: 0.3, duration: 1.9))
        played.append(PlayedNote(pitch: 43, start: 2.3, duration: 1.9))

        let url = FileManager.default.temporaryDirectory.appendingPathComponent("mcnotes-test.caf")
        try? FileManager.default.removeItem(at: url)
        try renderPiano(played, to: url)

        let notes = NoteDecoder.decode(try BasicPitch.run(samples: try AudioLoader.load(url)))
        let quantized = Quantizer.quantize(notes, bpm: 120)
        print("Transcribed:", quantized.map { "\($0.pitch)@\($0.start)+\($0.duration)" }.joined(separator: " "))

        var expected = Set(scale.enumerated().map { [$0 * 4, Int($1)] })
        expected.formUnion([[0, 48], [16, 43]])
        let found = Set(quantized.map { [$0.start, $0.pitch] })
        XCTAssertEqual(expected.subtracting(found), [], "played notes missing from transcription")
        // The model adds an occasional short ghost note (an overtone of a bass note); allow one.
        XCTAssertLessThanOrEqual(found.subtracting(expected).count, 1, "too many extra notes")

        let xml = MusicXML.string(notes: quantized, bpm: 120)
        let document = try XMLDocument(xmlString: xml)
        // The last note rings past the barline, so a third bar is possible.
        XCTAssertGreaterThanOrEqual(try document.nodes(forXPath: "//measure").count, 2)
    }

    func testSplitsNotesAtBarlinesWithTies() {
        // Half note starting on beat 4 of bar 1: quarter tied to quarter, then rests.
        let bars = MusicXML.bars([QuantizedNote(start: 12, duration: 8, pitch: 60)], barCount: 2)
        XCTAssertEqual(bars[0].map { MusicXML.values[$0.value].steps }, [12, 4])
        XCTAssertEqual(bars[0].map(\.pitches), [[], [60]])
        XCTAssertTrue(bars[0][1].tieStart)
        XCTAssertEqual(bars[1].map { MusicXML.values[$0.value].steps }, [4, 12])
        XCTAssertTrue(bars[1][0].tieStop)
        XCTAssertEqual(bars[1][1].pitches, [])
    }
}
