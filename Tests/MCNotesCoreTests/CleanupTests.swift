import XCTest
@testable import MCNotesCore

final class CleanupTests: XCTestCase {
    /// The simulator take of 24 December 2026: a C major scale after stray F, A and B.
    /// Not F major: B natural is not in that key.
    func testKeyAvoidsNotesOutsideTheScale() {
        let scale = [60, 62, 64, 65, 67, 69, 71, 72]
        let extra = [47, 53, 65, 65, 57, 69, 57, 53, 69]
        let notes = (scale + extra).enumerated().map { PieceNote(pitch: $1, start: $0 * 4, duration: 4, hand: .right) }
        XCTAssertEqual(Piece.detectKey(notes), 0)
    }

    func testKeyStillFindsSharpsAndFlats() {
        func key(_ pitches: [Int]) -> Int {
            Piece.detectKey(pitches.enumerated().map { PieceNote(pitch: $1, start: $0 * 4, duration: 4, hand: .right) })
        }
        XCTAssertEqual(key([67, 69, 71, 72, 74, 76, 78, 79]), 1)  // G major
        XCTAssertEqual(key([65, 67, 69, 70, 72, 74, 76, 77]), -1)  // F major
    }

    /// Notes played one per beat but released early are written as full beats, not as a short note and a rest.
    func testNotesReachTheNextNote() {
        let played = (0..<4).map { Note(start: Double($0) * 0.5, end: Double($0) * 0.5 + 0.3, pitch: 60 + $0, amplitude: 0.7) }
        let piece = Transcriber.piece(from: played, settings: TranscriptionSettings(bpm: 120), title: "")
        XCTAssertEqual(piece.notes.map(\.duration), [4, 4, 4, 2])
    }

    /// A staccato note followed by a long silence stays short.
    func testStaccatoStaysShort() {
        let played = [0.0, 1.0].map { Note(start: $0, end: $0 + 0.1, pitch: 60, amplitude: 0.7) }
        let piece = Transcriber.piece(from: played, settings: TranscriptionSettings(bpm: 120), title: "")
        XCTAssertEqual(piece.notes.map(\.duration), [1, 1])
    }

    /// Each hand is filled on its own: a bass note does not cut a held melody note, and the reverse.
    func testHandsAreFilledSeparately() {
        let played = [
            Note(start: 0, end: 0.3, pitch: 72, amplitude: 0.7), Note(start: 0.25, end: 0.4, pitch: 48, amplitude: 0.7),
            Note(start: 0.5, end: 0.8, pitch: 74, amplitude: 0.7),
        ]
        let piece = Transcriber.piece(from: played, settings: TranscriptionSettings(bpm: 120), title: "")
        XCTAssertEqual(piece.notes.first { $0.pitch == 72 }?.duration, 4)
    }

    /// Notes "heard" in the background hiss before the playing starts are dropped.
    func testFaintNotesAreDropped() {
        let rate = BasicPitch.sampleRate
        var generator = SystemRandomNumberGenerator()
        var samples = (0..<Int(6 * rate)).map { _ in Float.random(in: -0.002...0.002, using: &generator) }
        func tone(_ pitch: Int, at start: Double, level: Float) {
            let frequency = 440 * pow(2, Double(pitch - 69) / 12)
            for i in Int(start * rate)..<Int((start + 0.5) * rate) {
                samples[i] += level * Float(sin(2 * .pi * frequency * Double(i) / rate))
            }
        }
        tone(60, at: 3, level: 0.2)
        tone(64, at: 4, level: 0.1)
        tone(67, at: 5, level: 0.02)  // soft, but played
        let notes = [
            Note(start: 0.6, end: 0.8, pitch: 53, amplitude: 0.6), Note(start: 1.4, end: 1.6, pitch: 57, amplitude: 0.6),
            Note(start: 3, end: 3.5, pitch: 60, amplitude: 0.7), Note(start: 4, end: 4.5, pitch: 64, amplitude: 0.7),
            Note(start: 5, end: 5.5, pitch: 67, amplitude: 0.5),
        ]
        XCTAssertEqual(NoiseFilter.removeFaintNotes(notes, samples: samples).map(\.pitch), [60, 64, 67])
    }

    /// With nothing but playing in the take, no note is faint enough to drop.
    func testEvenPlayingKeepsEveryNote() {
        let rate = BasicPitch.sampleRate
        let samples = (0..<Int(2 * rate)).map { Float(0.1 * sin(2 * .pi * 440 * Double($0) / rate)) }
        let notes = [Note(start: 0, end: 1, pitch: 69, amplitude: 0.7), Note(start: 1, end: 2, pitch: 69, amplitude: 0.7)]
        XCTAssertEqual(NoiseFilter.removeFaintNotes(notes, samples: samples).count, 2)
    }
}
