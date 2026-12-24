import Foundation

/// Writes notes with their original (unquantized) timing as a single-track standard MIDI file.
public enum MIDIWriter {
    public static func data(notes: [Note], bpm: Double) -> Data {
        let ticksPerQuarter = 480
        func ticks(_ seconds: Double) -> Int { Int((seconds * bpm / 60 * Double(ticksPerQuarter)).rounded()) }

        // (tick, isNoteOn, pitch, velocity); note-offs sort before note-ons on the same tick.
        var events: [(tick: Int, on: Bool, pitch: Int, velocity: Int)] = []
        for note in notes {
            let velocity = min(127, max(1, Int(note.amplitude * 127)))
            events.append((ticks(note.start), true, note.pitch, velocity))
            events.append((max(ticks(note.end), ticks(note.start) + 1), false, note.pitch, 0))
        }
        events.sort { ($0.tick, $0.on ? 1 : 0) < ($1.tick, $1.on ? 1 : 0) }

        var track = Data()
        let microsecondsPerQuarter = Int(60_000_000 / bpm)
        track += [0x00, 0xFF, 0x51, 0x03] + bigEndian(microsecondsPerQuarter, bytes: 3)
        var last = 0
        for event in events {
            track += variableLength(event.tick - last)
            track += [event.on ? 0x90 : 0x80, UInt8(event.pitch), UInt8(event.velocity)]
            last = event.tick
        }
        track += [0x00, 0xFF, 0x2F, 0x00]

        var file = Data("MThd".utf8)
        file += bigEndian(6, bytes: 4) + bigEndian(0, bytes: 2) + bigEndian(1, bytes: 2) + bigEndian(ticksPerQuarter, bytes: 2)
        file += Data("MTrk".utf8) + bigEndian(track.count, bytes: 4) + track
        return file
    }

    private static func bigEndian(_ value: Int, bytes: Int) -> [UInt8] {
        (0..<bytes).reversed().map { UInt8((value >> ($0 * 8)) & 0xFF) }
    }

    private static func variableLength(_ value: Int) -> [UInt8] {
        var bytes = [UInt8(value & 0x7F)]
        var rest = value >> 7
        while rest > 0 {
            bytes.insert(UInt8(rest & 0x7F) | 0x80, at: 0)
            rest >>= 7
        }
        return bytes
    }
}
