import Foundation

/// A key or a pedal of a connected piano going down or up. `time`: seconds from the start of the take.
public struct KeyEvent: Equatable, Sendable {
    public var time: Double
    public var pitch: Int
    /// 1...127 for a key that goes down, 0 for one that is released. For a pedal: down from 64.
    public var velocity: Int
    /// Nil for a key. For a pedal its controller number, and `pitch` is 0.
    public var pedal: Int?

    /// The right pedal: every note sounds on until it is let up.
    public static let sustain = 64
    /// The middle pedal: the keys that are down when it is pressed sound on until it is let up.
    public static let sostenuto = 66

    public init(time: Double, pitch: Int, velocity: Int, pedal: Int? = nil) {
        self.time = time
        self.pitch = pitch
        self.velocity = velocity
        self.pedal = pedal
    }
}

/// The notes a piano sends over MIDI: exact, so nothing has to be listened for.
public enum KeyNotes {
    /// The key or pedal event in one word of a MIDI 1.0 message, as Core MIDI delivers it (Universal MIDI
    /// Packet, message type 2). Nil for everything else: the soft pedal and other controls, keys outside
    /// the piano, and the drum channel (10) of a keyboard that plays an accompaniment.
    public static func event(word: UInt32, time: Double) -> KeyEvent? {
        guard word >> 28 == 2, (word >> 16) & 0xF != 9 else { return nil }
        let status = (word >> 20) & 0xF, number = Int((word >> 8) & 0x7F), value = Int(word & 0x7F)
        switch status {
        case 0x9, 0x8:
            guard (21..<21 + BasicPitch.pitchCount).contains(number) else { return nil }
            return KeyEvent(time: time, pitch: number, velocity: status == 0x9 ? value : 0)
        case 0xB where number == KeyEvent.sustain || number == KeyEvent.sostenuto:
            return KeyEvent(time: time, pitch: 0, velocity: value, pedal: number)
        default:
            return nil
        }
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

    /// The notes as they sounded: from the key going down to its release, or to the pedal that held it
    /// being let up. A note still sounding at `end` stops there, and a key struck again while its note
    /// sounds ends that note where it is struck.
    public static func notes(_ events: [KeyEvent], end: Double) -> [Note] {
        var sounding: [Int: KeyEvent] = [:]
        /// Sounding notes whose key is up: a pedal holds them.
        var held: Set<Int> = []
        /// The notes the middle pedal holds.
        var caught: Set<Int> = []
        var sustain = false
        var sostenuto = false
        var notes: [Note] = []
        func stop(_ pitch: Int, at time: Double) {
            held.remove(pitch)
            guard let key = sounding.removeValue(forKey: pitch), time > key.time else { return }
            notes.append(Note(start: max(key.time, 0), end: time, pitch: pitch, amplitude: Float(key.velocity) / 127))
        }
        for event in events.sorted(by: { $0.time < $1.time }) where event.time < end {
            switch event.pedal {
            case nil where event.velocity > 0:
                stop(event.pitch, at: event.time)
                sounding[event.pitch] = event
            case nil:
                if sustain || caught.contains(event.pitch) { held.insert(event.pitch) } else { stop(event.pitch, at: event.time) }
            case KeyEvent.sustain:
                sustain = event.velocity >= 64
                if !sustain { for pitch in held.subtracting(caught) { stop(pitch, at: event.time) } }
            default:
                let down = event.velocity >= 64
                defer { sostenuto = down }
                if down {
                    // Only as it goes down: a pedal may send its value many times.
                    if !sostenuto { caught = Set(sounding.keys).subtracting(held) }
                } else {
                    let free = caught
                    caught = []
                    if !sustain { for pitch in held.intersection(free) { stop(pitch, at: event.time) } }
                }
            }
        }
        for pitch in Array(sounding.keys) { stop(pitch, at: end) }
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
