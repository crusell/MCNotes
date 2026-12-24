import Foundation

public struct TranscriptionSettings: Codable, Equatable, Sendable {
    public var bpm: Double
    public var time: TimeSignature
    public var fifths: Int?  // nil = detect from the notes
    public var shortestNote: Int  // grid units: 1 sixteenth, 2 eighth
    public var splitPitch: Int
    public var filter: Bool
    /// The beats measured in the recording, when the device can measure them.
    public var beatTrack: BeatTrack?
    /// Whether the notes are placed by `beatTrack` (when there is one) or by the fixed tempo `bpm`.
    public var followsBeats = true
    /// Sixteenths in one measured beat: 2 an eighth, 4 a quarter, 6 a dotted quarter, 8 a half. Nil = `usualBeatValue`.
    public var unitsPerBeat: Int?
    /// A take with notes from the keys of a connected piano is written from them. Off: the recording is listened to.
    public var usesKeys = true

    /// The beats to place the notes by, and what one of them is worth; nil = by the fixed tempo.
    public var beatsToFollow: (track: BeatTrack, unitsPerBeat: Int)? {
        guard followsBeats, let beatTrack, beatTrack.beats.count > 1 else { return nil }
        return (beatTrack, unitsPerBeat ?? usualBeatValue(beatTrack))
    }

    /// What a measured beat most likely is: a quarter, or in a metre of eighths an eighth when the beats are
    /// fast and a dotted quarter when they are slow.
    public func usualBeatValue(_ track: BeatTrack) -> Int {
        guard time.beatUnit == 8 else { return 4 }
        return track.interval < 0.6 ? 2 : 6
    }

    /// From a file: takes written before the beats were measured have none.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        bpm = try container.decode(Double.self, forKey: .bpm)
        time = try container.decode(TimeSignature.self, forKey: .time)
        fifths = try container.decodeIfPresent(Int.self, forKey: .fifths)
        shortestNote = try container.decode(Int.self, forKey: .shortestNote)
        splitPitch = try container.decode(Int.self, forKey: .splitPitch)
        filter = try container.decode(Bool.self, forKey: .filter)
        beatTrack = try container.decodeIfPresent(BeatTrack.self, forKey: .beatTrack)
        followsBeats = try container.decodeIfPresent(Bool.self, forKey: .followsBeats) ?? true
        unitsPerBeat = try container.decodeIfPresent(Int.self, forKey: .unitsPerBeat)
        usesKeys = try container.decodeIfPresent(Bool.self, forKey: .usesKeys) ?? true
    }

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

/// Where the beats of a recording are, in seconds from its start.
public struct BeatTrack: Codable, Equatable, Sendable {
    public var beats: [Double]
    /// The beats that start a bar, as far as they are known.
    public var bars: [Double]

    public init(beats: [Double], bars: [Double] = []) {
        self.beats = beats
        self.bars = bars
    }

    /// Seconds from one beat to the next, on average. Needs two beats.
    public var interval: Double { (beats[beats.count - 1] - beats[0]) / Double(beats.count - 1) }

    /// Quarter notes per minute, when one beat is `unitsPerBeat` sixteenths.
    public func quarterBPM(unitsPerBeat: Int) -> Double { 60 / interval * Double(unitsPerBeat) / 4 }

    /// A time counted in beats from the first one, with fractions. Before the first beat and after the last
    /// one it goes on at the length of the nearest beat. Needs two beats.
    func position(of time: Double) -> Double {
        let last = beats.count - 1
        if time <= beats[0] { return (time - beats[0]) / (beats[1] - beats[0]) }
        if time >= beats[last] { return Double(last) + (time - beats[last]) / (beats[last] - beats[last - 1]) }
        let next = beats.firstIndex { $0 > time }!
        return Double(next - 1) + (time - beats[next - 1]) / (beats[next] - beats[next - 1])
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
