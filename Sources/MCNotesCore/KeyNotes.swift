import Foundation

/// A key of a connected piano going down or up. `time`: seconds from the start of the take.
public struct KeyEvent: Equatable, Sendable {
    public var time: Double
    public var pitch: Int
    /// 1...127 for a key that goes down, 0 for one that is released.
    public var velocity: Int

    public init(time: Double, pitch: Int, velocity: Int) {
        self.time = time
        self.pitch = pitch
        self.velocity = velocity
    }
}

/// The notes a piano sends over MIDI: exact, so nothing has to be listened for.
public enum KeyNotes {
    /// The key event in one word of a MIDI 1.0 message, as Core MIDI delivers it (Universal MIDI Packet,
    /// message type 2). Nil for everything else: pedals, other controls, keys outside the piano, and the
    /// drum channel (10) of a keyboard that plays an accompaniment.
    public static func event(word: UInt32, time: Double) -> KeyEvent? {
        guard word >> 28 == 2, (word >> 16) & 0xF != 9 else { return nil }
        let status = (word >> 20) & 0xF, pitch = Int((word >> 8) & 0x7F), velocity = Int(word & 0x7F)
        guard status == 0x9 || status == 0x8, (21..<21 + BasicPitch.pitchCount).contains(pitch) else { return nil }
        return KeyEvent(time: time, pitch: pitch, velocity: status == 0x9 ? velocity : 0)
    }

    /// The key events in the words of one packet. Longer messages (system exclusive, MIDI 2.0) are
    /// stepped over whole: their later words are data, and could look like a key.
    public static func events(words: [UInt32], time: Double) -> [KeyEvent] {
        var events: [KeyEvent] = []
        var index = 0
        while index < words.count {
            if let event = event(word: words[index], time: time) { events.append(event) }
            switch words[index] >> 28 {
            case 3, 4: index += 2
            case 5: index += 4
            default: index += 1
            }
        }
        return events
    }

    /// Pairs every key that went down with its release. A key still down at `end` is released there,
    /// and one struck again before its release ends where it is struck.
    public static func notes(_ events: [KeyEvent], end: Double) -> [Note] {
        var down: [Int: KeyEvent] = [:]
        var notes: [Note] = []
        func release(_ pitch: Int, at time: Double) {
            guard let key = down.removeValue(forKey: pitch), time > key.time else { return }
            notes.append(Note(start: max(key.time, 0), end: time, pitch: pitch, amplitude: Float(key.velocity) / 127))
        }
        for event in events.sorted(by: { $0.time < $1.time }) where event.time < end {
            release(event.pitch, at: event.time)
            if event.velocity > 0 { down[event.pitch] = event }
        }
        for pitch in Array(down.keys) { release(pitch, at: end) }
        return notes.sorted { ($0.start, $0.pitch) < ($1.start, $1.pitch) }
    }
}

extension NoteActivations {
    /// What Compare shows for notes that came from the keys: full where a key was down. At the frame
    /// rate of the model, which Compare's measures of a note are set for.
    public init(notes: [Note], duration: Double) {
        let rate = BasicPitch.framesPerSecond
        let frames = max(1, Int((duration * rate).rounded(.up)))
        var values = [Float](repeating: 0, count: frames * BasicPitch.pitchCount)
        for note in notes where (21..<21 + BasicPitch.pitchCount).contains(note.pitch) {
            let from = max(0, Int(note.start * rate)), to = min(frames, Int((note.end * rate).rounded(.up)))
            for frame in from..<max(from, to) { values[frame * BasicPitch.pitchCount + note.pitch - 21] = 1 }
        }
        self.init(framesPerSecond: rate, frameCount: frames, values: values)
    }
}
