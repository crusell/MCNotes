import Foundation

/// A note on a sixteenth-note grid. `start` 0 is the first beat of bar 1.
public struct QuantizedNote: Hashable {
    public var start: Int
    public var duration: Int
    public var pitch: Int

    public init(start: Int, duration: Int, pitch: Int) {
        self.start = start
        self.duration = duration
        self.pitch = pitch
    }
}

public enum Quantizer {
    /// Snaps notes to sixteenths at a fixed tempo. The first note is placed on beat 1 of bar 1.
    public static func quantize(_ notes: [Note], bpm: Double) -> [QuantizedNote] {
        guard let first = notes.map(\.start).min() else { return [] }
        let step = 60 / bpm / 4
        var longest: [[Int]: Int] = [:]  // [start, pitch] -> duration
        for note in notes {
            let start = Int(((note.start - first) / step).rounded())
            let duration = max(1, Int(((note.end - note.start) / step).rounded()))
            longest[[start, note.pitch]] = max(longest[[start, note.pitch]] ?? 0, duration)
        }
        return longest
            .map { QuantizedNote(start: $0.key[0], duration: $0.value, pitch: $0.key[1]) }
            .sorted { ($0.start, $0.pitch) < ($1.start, $1.pitch) }
    }
}

/// Writes a two-staff piano part in 4/4, C major. Each staff is one voice:
/// notes starting together form a chord, and a chord ends where the next one starts.
public enum MusicXML {
    static let stepsPerBar = 16
    // Sixteenths -> (type, dotted, grid the value must start on: its own length, or the dot's length if dotted)
    static let values: [(steps: Int, type: String, dotted: Bool, align: Int)] = [
        (16, "whole", false, 16), (12, "half", true, 4), (8, "half", false, 8), (6, "quarter", true, 2),
        (4, "quarter", false, 4), (3, "eighth", true, 1), (2, "eighth", false, 2), (1, "16th", false, 1),
    ]
    static let spelling: [(step: String, alter: Int)] = [
        ("C", 0), ("C", 1), ("D", 0), ("D", 1), ("E", 0), ("F", 0),
        ("F", 1), ("G", 0), ("G", 1), ("A", 0), ("A", 1), ("B", 0),
    ]

    struct Piece {
        var pitches: [Int]  // empty = rest
        var value: Int  // index into `values`
        var tieStart = false
        var tieStop = false
    }

    public static func string(notes: [QuantizedNote], bpm: Double, splitPitch: Int = 60) -> String {
        let end = notes.map { $0.start + $0.duration }.max() ?? 0
        let barCount = max(1, (end + stepsPerBar - 1) / stepsPerBar)
        let staves = [
            bars(notes.filter { $0.pitch >= splitPitch }, barCount: barCount),
            bars(notes.filter { $0.pitch < splitPitch }, barCount: barCount),
        ]

        var xml = """
            <?xml version="1.0" encoding="UTF-8"?>
            <!DOCTYPE score-partwise PUBLIC "-//Recordare//DTD MusicXML 4.0 Partwise//EN" "http://www.musicxml.org/dtds/partwise.dtd">
            <score-partwise version="4.0">
            <part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
            <part id="P1">

            """
        let tempo = Int(bpm.rounded())
        for bar in 0..<barCount {
            xml += "<measure number=\"\(bar + 1)\">\n"
            if bar == 0 {
                xml += """
                    <attributes><divisions>4</divisions><key><fifths>0</fifths></key>\
                    <time><beats>4</beats><beat-type>4</beat-type></time><staves>2</staves>\
                    <clef number="1"><sign>G</sign><line>2</line></clef>\
                    <clef number="2"><sign>F</sign><line>4</line></clef></attributes>
                    <direction placement="above"><direction-type><metronome><beat-unit>quarter</beat-unit>\
                    <per-minute>\(tempo)</per-minute></metronome></direction-type><staff>1</staff>\
                    <sound tempo="\(tempo)"/></direction>

                    """
            }
            for (index, staff) in staves.enumerated() {
                if index == 1 { xml += "<backup><duration>\(stepsPerBar)</duration></backup>\n" }
                for piece in staff[bar] { xml += noteXML(piece, staff: index + 1) }
            }
            xml += "</measure>\n"
        }
        return xml + "</part>\n</score-partwise>\n"
    }

    /// Turns one staff's notes into bars of chords and rests, split at barlines and into writable values.
    static func bars(_ notes: [QuantizedNote], barCount: Int) -> [[Piece]] {
        var result = [[Piece]](repeating: [], count: barCount)

        func emit(_ pitches: [Int], from: Int, to: Int) {
            var position = from
            while position < to {
                let inBar = position % stepsPerBar
                let room = min(to - position, stepsPerBar - inBar)
                let value = values.firstIndex { $0.steps <= room && inBar % $0.align == 0 }!
                let next = position + values[value].steps
                result[position / stepsPerBar].append(Piece(
                    pitches: pitches, value: value,
                    tieStart: !pitches.isEmpty && next < to,
                    tieStop: !pitches.isEmpty && position > from))
                position = next
            }
        }

        let chords = Dictionary(grouping: notes, by: \.start).sorted { $0.key < $1.key }
        var cursor = 0
        for (index, chord) in chords.enumerated() {
            let start = chord.key
            let nextStart = index + 1 < chords.count ? chords[index + 1].key : Int.max
            let end = min(start + chord.value.map(\.duration).max()!, nextStart)
            emit([], from: cursor, to: start)
            emit(chord.value.map(\.pitch).sorted(), from: start, to: end)
            cursor = end
        }
        emit([], from: cursor, to: barCount * stepsPerBar)
        return result
    }

    static func noteXML(_ piece: Piece, staff: Int) -> String {
        let value = values[piece.value]
        let tail = "<duration>\(value.steps)</duration>"
        let type = "<voice>\(staff)</voice><type>\(value.type)</type>\(value.dotted ? "<dot/>" : "")<staff>\(staff)</staff>"
        if piece.pitches.isEmpty { return "<note><rest/>\(tail)\(type)</note>\n" }

        let ties = (piece.tieStop ? "<tie type=\"stop\"/>" : "") + (piece.tieStart ? "<tie type=\"start\"/>" : "")
        let tied = (piece.tieStop ? "<tied type=\"stop\"/>" : "") + (piece.tieStart ? "<tied type=\"start\"/>" : "")
        let notations = tied.isEmpty ? "" : "<notations>\(tied)</notations>"
        var xml = ""
        for (index, pitch) in piece.pitches.enumerated() {
            let name = spelling[pitch % 12]
            let alter = name.alter == 0 ? "" : "<alter>\(name.alter)</alter>"
            xml += "<note>\(index > 0 ? "<chord/>" : "")<pitch><step>\(name.step)</step>\(alter)"
            xml += "<octave>\(pitch / 12 - 1)</octave></pitch>\(tail)\(ties)\(type)\(notations)</note>\n"
        }
        return xml
    }
}
