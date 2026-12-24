import Foundation

public struct TranscriptionSettings: Codable, Equatable, Sendable {
    public var bpm: Double
    public var time: TimeSignature
    public var fifths: Int?  // nil = detect from the notes
    public var shortestNote: Int  // grid units: 1 sixteenth, 2 eighth
    public var splitPitch: Int
    public var filter: Bool

    public init(
        bpm: Double = 120, time: TimeSignature = TimeSignature(), fifths: Int? = nil,
        shortestNote: Int = 1, splitPitch: Int = 60, filter: Bool = true
    ) {
        self.bpm = bpm
        self.time = time
        self.fifths = fifths
        self.shortestNote = shortestNote
        self.splitPitch = splitPitch
        self.filter = filter
    }
}

/// Result of listening, before quantizing.
public struct Transcription: Codable, Equatable, Sendable {
    public var notes: [Note]
    public var activations: NoteActivations
    public var duration: Double  // seconds of audio

    public init(notes: [Note], activations: NoteActivations, duration: Double) {
        self.notes = notes
        self.activations = activations
        self.duration = duration
    }
}

/// Time-by-pitch grid of the model's note activation (0...1), stored as one byte per cell.
public struct NoteActivations: Codable, Equatable, Sendable {
    public let framesPerSecond: Double
    public let frameCount: Int
    private let bytes: Data

    /// `values`: one row per frame, one column per piano key (A0...C8).
    public init(framesPerSecond: Double, frameCount: Int, values: [Float]) {
        self.framesPerSecond = framesPerSecond
        self.frameCount = frameCount
        bytes = Data(values.prefix(frameCount * BasicPitch.pitchCount).map { UInt8(max(0, min(1, $0)) * 255) })
    }

    /// `pitch` is a MIDI number. Outside the grid the value is 0.
    public func value(frame: Int, pitch: Int) -> Float {
        let index = frame * BasicPitch.pitchCount + pitch - 21
        guard frame >= 0, (21..<21 + BasicPitch.pitchCount).contains(pitch), index < bytes.count else { return 0 }
        return Float(bytes[bytes.startIndex + index]) / 255
    }
}

public enum TranscriptionStage: String, Sendable {
    case loading, cleaning, listening, writing
}
