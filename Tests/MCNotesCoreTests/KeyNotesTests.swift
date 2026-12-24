import XCTest
@testable import MCNotesCore

final class KeyNotesTests: XCTestCase {
    func testWordsFromThePiano() {
        // Note on, channel 1, middle C, velocity 100.
        XCTAssertEqual(KeyNotes.event(word: 0x2090_3C64, time: 1), KeyEvent(time: 1, pitch: 60, velocity: 100))
        // Note off, and note on with velocity 0: both a release. Any channel.
        XCTAssertEqual(KeyNotes.event(word: 0x2083_3C40, time: 2), KeyEvent(time: 2, pitch: 60, velocity: 0))
        XCTAssertEqual(KeyNotes.event(word: 0x2095_3C00, time: 2), KeyEvent(time: 2, pitch: 60, velocity: 0))
        // The sustain pedal, a system message, a key below the piano.
        XCTAssertNil(KeyNotes.event(word: 0x20B0_407F, time: 0))
        XCTAssertNil(KeyNotes.event(word: 0x10F8_0000, time: 0))
        XCTAssertNil(KeyNotes.event(word: 0x2090_0A64, time: 0))
    }

    func testKeysBecomeNotes() {
        let notes = KeyNotes.notes([
            KeyEvent(time: 0.5, pitch: 60, velocity: 127), KeyEvent(time: 1.0, pitch: 60, velocity: 0),
            KeyEvent(time: 1.0, pitch: 64, velocity: 64), KeyEvent(time: 0.5, pitch: 48, velocity: 80),
            KeyEvent(time: 1.5, pitch: 64, velocity: 0),
        ], end: 3)
        XCTAssertEqual(notes.map(\.pitch), [48, 60, 64])
        XCTAssertEqual(notes.map(\.start), [0.5, 0.5, 1.0])
        // The bass key is still down when the take ends.
        XCTAssertEqual(notes.map(\.end), [3, 1.0, 1.5])
        XCTAssertEqual(notes[1].amplitude, 1)
    }

    func testAKeyStruckTwiceWithoutARelease() {
        let notes = KeyNotes.notes([
            KeyEvent(time: 0, pitch: 60, velocity: 90), KeyEvent(time: 1, pitch: 60, velocity: 90),
            KeyEvent(time: 2, pitch: 60, velocity: 0), KeyEvent(time: 2.5, pitch: 62, velocity: 0),
        ], end: 4)
        XCTAssertEqual(notes.map(\.start), [0, 1])
        XCTAssertEqual(notes.map(\.end), [1, 2])
    }

    func testActivationsShowTheKeys() {
        let activations = NoteActivations(notes: [Note(start: 1, end: 2, pitch: 60, amplitude: 1)], duration: 3)
        XCTAssertEqual(activations.value(frame: Int(1.5 * activations.framesPerSecond), pitch: 60), 1)
        XCTAssertEqual(activations.value(frame: Int(0.5 * activations.framesPerSecond), pitch: 60), 0)
        XCTAssertEqual(activations.value(frame: Int(1.5 * activations.framesPerSecond), pitch: 61), 0)
        XCTAssertEqual(Double(activations.frameCount) / activations.framesPerSecond, 3, accuracy: 0.05)
    }

    func testDataWordsOfLongMessagesAreNotKeys() {
        // System exclusive (type 3) is two words; its second word here looks like middle C going down.
        let words: [UInt32] = [0x3006_0102, 0x2090_3C50, 0x2090_4050, 0x2099_3C50]
        XCTAssertEqual(KeyNotes.events(words: words, time: 1), [KeyEvent(time: 1, pitch: 64, velocity: 80)])
    }
}
