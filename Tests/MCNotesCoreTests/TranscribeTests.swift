import XCTest
@testable import MCNotesCore

final class TranscribeTests: XCTestCase {
    /// Three quarter notes, long enough for more than one model window.
    static let file: URL = {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("mcnotes-transcribe.caf")
        try? FileManager.default.removeItem(at: url)
        try! renderPiano([60, 64, 67].enumerated().map { PlayedNote(pitch: $1, start: 0.3 + Double($0) * 0.5, duration: 0.45) }, to: url)
        return url
    }()

    final class Log: @unchecked Sendable {
        private let lock = NSLock()
        private var items: [(Double, TranscriptionStage)] = []
        func add(_ fraction: Double, _ stage: TranscriptionStage) { lock.withLock { items.append((fraction, stage)) } }
        var all: [(Double, TranscriptionStage)] { lock.withLock { items } }
    }

    func testProgressReachesOneAndActivationsMatchNotes() throws {
        let log = Log()
        let result = try Transcriber.transcribe(file: Self.file, filter: true) { log.add($0, $1) }

        let fractions = log.all.map(\.0)
        XCTAssertEqual(fractions, fractions.sorted(), "progress never goes back")
        XCTAssertEqual(fractions.first, 0)
        XCTAssertEqual(fractions.last, 1)
        var stages: [TranscriptionStage] = []
        for stage in log.all.map(\.1) where stages.last != stage { stages.append(stage) }
        XCTAssertEqual(stages, [.loading, .cleaning, .listening, .writing])

        XCTAssertEqual(Set(result.notes.map(\.pitch)).intersection([60, 64, 67]), [60, 64, 67])
        XCTAssertEqual(result.duration, Double(try AudioLoader.load(Self.file).count) / BasicPitch.sampleRate, accuracy: 0.001)
        let activations = result.activations
        XCTAssertEqual(Double(activations.frameCount) / activations.framesPerSecond, result.duration, accuracy: 0.1)
        // The model is sure of a note in the middle of it, and of no note far below it.
        let note = result.notes.first { $0.pitch == 64 }!
        let frame = Int((note.start + note.end) / 2 * activations.framesPerSecond)
        XCTAssertGreaterThan(activations.value(frame: frame, pitch: 64), 0.3)
        XCTAssertLessThan(activations.value(frame: frame, pitch: 30), 0.2)
        XCTAssertEqual(activations.value(frame: frame, pitch: 120), 0)
        XCTAssertEqual(activations.value(frame: activations.frameCount, pitch: 64), 0)

        XCTAssertEqual(try JSONDecoder().decode(Transcription.self, from: JSONEncoder().encode(result)), result)
    }

    func testCancellationThrows() async {
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try Transcriber.transcribe(file: Self.file, filter: false) { _, _ in }
        }
        do {
            _ = try await task.value
            XCTFail("should have thrown")
        } catch {
            XCTAssertTrue(error is CancellationError, "\(error)")
        }
    }
}
