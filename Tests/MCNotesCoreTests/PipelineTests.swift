import XCTest
@testable import MCNotesCore

final class PipelineTests: XCTestCase {
    static let scale: [UInt8] = [60, 62, 64, 65, 67, 69, 71, 72]

    /// Two bars at 120 bpm: C major scale in quarters (right hand), C3 then G2 whole notes (left hand).
    static let clean: [Float] = {
        var played = scale.enumerated().map { PlayedNote(pitch: $1, start: 0.3 + Double($0) * 0.5, duration: 0.45) }
        played.append(PlayedNote(pitch: 48, start: 0.3, duration: 1.9))
        played.append(PlayedNote(pitch: 43, start: 2.3, duration: 1.9))
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("mcnotes-test.caf")
        try? FileManager.default.removeItem(at: url)
        try! renderPiano(played, to: url)
        return try! AudioLoader.load(url)
    }()

    static let peak = clean.map(abs).max()!

    /// Checks that every played note is found on its beat, with at most `extras` other notes.
    func assertTranscribes(_ samples: [Float], filter: Bool = true, extras: Int = 1, line: UInt = #line) throws -> [QuantizedNote] {
        let quantized = Quantizer.quantize(try Transcriber.notes(samples: samples, filter: filter), bpm: 120)
        var expected = Set(Self.scale.enumerated().map { [$0 * 4, Int($1)] })
        expected.formUnion([[0, 48], [16, 43]])
        let found = Set(quantized.map { [$0.start, $0.pitch] })
        XCTAssertEqual(expected.subtracting(found), [], "played notes missing", line: line)
        // The model adds an occasional short ghost note (an overtone of a bass note); allow one.
        let extra = found.subtracting(expected)
        XCTAssertLessThanOrEqual(extra.count, extras, "extra notes \(extra)", line: line)
        return quantized
    }

    func testTranscribesSynthesizedPiano() throws {
        _ = try assertTranscribes(Self.clean, filter: false)
        let quantized = try assertTranscribes(Self.clean)

        let document = try XMLDocument(xmlString: MusicXML.string(notes: quantized, bpm: 120))
        // The last note rings past the barline, so a third bar is possible.
        XCTAssertGreaterThanOrEqual(try document.nodes(forXPath: "//measure").count, 2)
    }

    func testFilterRemovesHumAndHiss() throws {
        let room = Interference.room(count: Self.clean.count, level: 0.1 * Self.peak)
        let mixed = zip(Self.clean, room).map(+)
        let unfiltered = try Transcriber.notes(samples: mixed, filter: false)
        XCTAssertTrue(unfiltered.contains { $0.pitch == 31 }, "hum should show up as G1 without the filter")
        _ = try assertTranscribes(mixed)
    }

    func testFilterRemovesBirdWhistles() throws {
        let birds = Interference.birds(count: Self.clean.count, level: 0.2 * Self.peak)
        let mixed = zip(Self.clean, birds).map(+)
        let unfiltered = try Transcriber.notes(samples: mixed, filter: false)
        XCTAssertTrue(unfiltered.contains { $0.pitch == 103 }, "whistle should show up as G7 without the filter")
        _ = try assertTranscribes(mixed)
    }

    func testFilterKeepsStruckHighNotes() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("mcnotes-high.caf")
        try? FileManager.default.removeItem(at: url)
        let pitches: [UInt8] = [84, 91, 96, 103]
        try renderPiano(pitches.enumerated().map { PlayedNote(pitch: $1, start: 0.3 + Double($0) * 0.5, duration: 0.4) }, to: url)
        let samples = try AudioLoader.load(url)
        let unfiltered = Set(try Transcriber.notes(samples: samples, filter: false).map(\.pitch))
        let filtered = Set(try Transcriber.notes(samples: samples).map(\.pitch))
        XCTAssertEqual(filtered, unfiltered)
        XCTAssertTrue(filtered.isSuperset(of: pitches.map(Int.init)), "found \(filtered.sorted())")
    }

    func testFilterWorksThroughLongAudioInStretches() throws {
        // 150 s is split into stretches; the result must line up sample for sample with the input.
        let count = Int(150 * BasicPitch.sampleRate)
        let tone = (0..<count).map { i in i % 44100 < 22050 ? Float(sin(Double(i) * 0.125)) * 0.3 : 0 }
        var fractions: [Double] = []
        let filtered = try NoiseFilter.removeSteadyNoise(tone) { fractions.append($0) }
        XCTAssertEqual(fractions, [0, 1.0 / 3, 2.0 / 3])
        XCTAssertEqual(filtered.count, count)
        XCTAssertLessThan(zip(tone, filtered).map { abs($0 - $1) }.max()!, 0.01)
    }

    func testSpectrogramRoundTrip() {
        let signal = (0..<8000).map { Float(sin(Double($0) * 0.05)) }
        let back = Spectrogram(signal).samples()
        XCTAssertLessThan(zip(signal, back).map { abs($0 - $1) }.max()!, 1e-3)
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
