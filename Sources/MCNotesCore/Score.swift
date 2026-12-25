import Foundation

/// A note on a sixteenth-note grid. `start` 0 is the first beat of bar 1.
public struct QuantizedNote: Hashable {
    public var start: Int
    public var duration: Int
    public var pitch: Int
    public var spelling: Int?  // how to write a black key: -1 flat, 1 sharp, nil from the key

    public init(start: Int, duration: Int, pitch: Int, spelling: Int? = nil) {
        self.start = start
        self.duration = duration
        self.pitch = pitch
        self.spelling = spelling
    }
}

public enum Quantizer {
    /// Snaps notes to every `grid` sixteenths at a fixed tempo. The first note is placed on beat 1 of bar 1.
    public static func quantize(_ notes: [Note], bpm: Double, grid: Int = 1) -> [QuantizedNote] {
        guard let first = notes.map(\.start).min() else { return [] }
        let step = 60 / bpm / 4 * Double(grid)
        var longest: [[Int]: Int] = [:]  // [start, pitch] -> duration
        let starts = together(notes.map { ($0.start - first) / step }, weak: grid == 1)
        for (note, start) in zip(notes, starts) {
            let start = start * grid
            let duration = max(1, Int(((note.end - note.start) / step).rounded())) * grid
            longest[[start, note.pitch]] = max(longest[[start, note.pitch]] ?? 0, duration)
        }
        return written(longest)
    }

    /// Snaps notes to every `grid` sixteenths between the measured beats, so that the writing follows playing
    /// that speeds up and slows down. One beat is `unitsPerBeat` sixteenths. The piece starts at the bar line
    /// before the first note when the bars are known, otherwise at the beat the first note belongs to.
    /// `track` needs two beats.
    ///
    /// The measured bars can be shorter than the bars to write (`unitsPerBar` sixteenths): a 12/8 measured
    /// as bars of three eighths. Then the first note below `bass` says which of them starts a bar, since a
    /// piece that begins with an upbeat begins it in the melody; the upbeat gets a bar of its own.
    public static func quantize(
        _ notes: [Note], track: BeatTrack, unitsPerBeat: Int, grid: Int = 1, unitsPerBar: Int? = nil, bass: Int = 60
    ) -> [QuantizedNote] {
        guard let first = notes.map(\.start).min() else { return [] }
        // A note played a little before its beat still belongs to that beat.
        let firstBeat = track.position(of: first) + 0.25
        let bar = track.bars.last { track.position(of: $0) <= firstBeat }
        var origin = bar.map { track.position(of: $0).rounded() } ?? firstBeat.rounded(.down)
        var downbeat: (from: Double, position: Double)?
        if let unitsPerBar, track.bars.count > 1, let low = notes.filter({ $0.pitch < bass }).map(\.start).min() {
            let measured = ((track.position(of: track.bars.last!) - track.position(of: track.bars[0]))
                / Double(track.bars.count - 1)).rounded()
            let written = Double(unitsPerBar) / Double(unitsPerBeat)
            if measured >= 1, measured < written, written.truncatingRemainder(dividingBy: measured) == 0 {
                origin = track.position(of: track.bars.min { abs($0 - low) < abs($1 - low) }!).rounded()
                // That note is the first beat of its bar, also when it was played early.
                if origin - track.position(of: low) < 1 { downbeat = (low, origin) }
                while origin > firstBeat { origin -= written }
            }
        }
        func units(_ time: Double) -> Double {
            var position = track.position(of: time)
            if let downbeat, time >= downbeat.from { position = max(position, downbeat.position) }
            return (position - origin) * Double(unitsPerBeat) / Double(grid)
        }
        var longest: [[Int]: Int] = [:]  // [start, pitch] -> duration
        let positions = notes.map { units($0.start) }
        for (index, start) in together(positions, weak: grid == 1).enumerated() {
            let note = notes[index]
            let start = max(0, start) * grid
            let duration = max(1, Int((units(note.end) - positions[index]).rounded())) * grid
            longest[[start, note.pitch]] = max(longest[[start, note.pitch]] ?? 0, duration)
        }
        return written(longest)
    }

    /// The grid step of every position. Notes struck within four tenths of a step of each other are one
    /// chord, played a little apart, and get one step: the one their middle is nearest to.
    private static func together(_ positions: [Double], weak: Bool) -> [Int] {
        var steps = [Int](repeating: 0, count: positions.count)
        var chord: [Int] = []
        func place() {
            let middle = chord.map { positions[$0] }.reduce(0, +) / Double(chord.count)
            var step = Int(middle.rounded())
            // Between the steps of twice the length a note has to be clearly off them: playing is not that exact.
            if weak, step % 2 != 0, abs(middle - Double(step)) > 0.3 { step += middle > Double(step) ? 1 : -1 }
            for index in chord { steps[index] = step }
            chord = []
        }
        for index in positions.indices.sorted(by: { positions[$0] < positions[$1] }) {
            if let first = chord.first, positions[index] - positions[first] > 0.4 { place() }
            chord.append(index)
        }
        if !chord.isEmpty { place() }
        return steps
    }

    private static func written(_ longest: [[Int]: Int]) -> [QuantizedNote] {
        longest
            .map { QuantizedNote(start: $0.key[0], duration: $0.value, pitch: $0.key[1]) }
            .sorted { ($0.start, $0.pitch) < ($1.start, $1.pitch) }
    }
}

/// Writes a two-staff piano part. Each staff is one voice:
/// notes starting together form a chord, and a chord ends where the next one starts.
public enum MusicXML {
    static let stepsPerBar = 16
    // Sixteenths -> (type, dotted, grid the value must start on in 4/4: its own length, or the dot's length if dotted)
    static let values: [(steps: Int, type: String, dotted: Bool, align: Int)] = [
        (16, "whole", false, 16), (12, "half", true, 4), (8, "half", false, 8), (6, "quarter", true, 2),
        (4, "quarter", false, 4), (3, "eighth", true, 1), (2, "eighth", false, 2), (1, "16th", false, 1),
    ]
    /// A chord or rest of one writable value.
    struct Segment {
        var pitches: [Int]  // empty = rest
        var spellings: [Int?] = []  // per pitch
        var value: Int  // index into `values`
        var tieStart = false
        var tieStop = false
    }

    /// 4/4 in C major, hands split at `splitPitch`.
    public static func string(notes: [QuantizedNote], bpm: Double, splitPitch: Int = 60) -> String {
        string(
            staves: [notes.filter { $0.pitch >= splitPitch }, notes.filter { $0.pitch < splitPitch }],
            bpm: bpm, time: TimeSignature(), fifths: 0, title: nil)
    }

    /// `staves`: the notes of the upper and the lower staff.
    static func string(staves: [[QuantizedNote]], bpm: Double, time: TimeSignature, fifths: Int, title: String?) -> String {
        let unitsPerBar = time.unitsPerBar
        let barCount = time.barCount(end: staves.joined().map { $0.start + $0.duration }.max() ?? 0)
        let staves = staves.map { bars($0, barCount: barCount, unitsPerBar: unitsPerBar, group: time.unitsPerGroup) }

        var xml = """
            <?xml version="1.0" encoding="UTF-8"?>
            <!DOCTYPE score-partwise PUBLIC "-//Recordare//DTD MusicXML 4.0 Partwise//EN" "http://www.musicxml.org/dtds/partwise.dtd">
            <score-partwise version="4.0">

            """
        if let title {
            let escaped = title.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            xml += "<work><work-title>\(escaped)</work-title></work>\n"
        }
        xml += """
            <part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
            <part id="P1">

            """
        let tempo = Int(bpm.rounded())
        for bar in 0..<barCount {
            xml += "<measure number=\"\(bar + 1)\">\n"
            if bar == 0 {
                xml += """
                    <attributes><divisions>4</divisions><key><fifths>\(fifths)</fifths></key>\
                    <time><beats>\(time.beats)</beats><beat-type>\(time.beatUnit)</beat-type></time><staves>2</staves>\
                    <clef number="1"><sign>G</sign><line>2</line></clef>\
                    <clef number="2"><sign>F</sign><line>4</line></clef></attributes>
                    <direction placement="above"><direction-type><metronome><beat-unit>quarter</beat-unit>\
                    <per-minute>\(tempo)</per-minute></metronome></direction-type><staff>1</staff>\
                    <sound tempo="\(tempo)"/></direction>

                    """
            }
            for (index, staff) in staves.enumerated() {
                if index == 1 { xml += "<backup><duration>\(unitsPerBar)</duration></backup>\n" }
                for segment in staff[bar] { xml += noteXML(segment, staff: index + 1, fifths: fifths) }
            }
            xml += "</measure>\n"
        }
        return xml + "</part>\n</score-partwise>\n"
    }

    /// Turns one staff's notes into bars of chords and rests, split at barlines and into writable values.
    /// `group`: values also split here inside a bar (the dotted-quarter beat of 6/8), unless they fill the bar.
    static func bars(_ notes: [QuantizedNote], barCount: Int, unitsPerBar: Int = stepsPerBar, group: Int? = nil) -> [[Segment]] {
        var result = [[Segment]](repeating: [], count: barCount)
        let group = group ?? unitsPerBar
        // Where the beat does not divide by a value's 4/4 grid, the value may start twice as often:
        // a half note on any beat of 3/4, a quarter on the first or second eighth of a 6/8 beat.
        let aligns = values.map { group % $0.align == 0 ? $0.align : $0.align / 2 }

        func emit(_ chord: [QuantizedNote], from: Int, to: Int) {
            var position = from
            while position < to {
                var offset = position % unitsPerBar
                var room = min(to - position, unitsPerBar - offset)
                if !(offset == 0 && room == unitsPerBar) {
                    offset %= group
                    room = min(room, group - offset)
                }
                let value = values.indices.first { values[$0].steps <= room && offset % aligns[$0] == 0 }!
                let next = position + values[value].steps
                result[position / unitsPerBar].append(Segment(
                    pitches: chord.map(\.pitch), spellings: chord.map(\.spelling), value: value,
                    tieStart: !chord.isEmpty && next < to,
                    tieStop: !chord.isEmpty && position > from))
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
            emit(chord.value.sorted { $0.pitch < $1.pitch }, from: start, to: end)
            cursor = end
        }
        emit([], from: cursor, to: barCount * unitsPerBar)
        return result
    }

    static func noteXML(_ segment: Segment, staff: Int, fifths: Int) -> String {
        let value = values[segment.value]
        let tail = "<duration>\(value.steps)</duration>"
        let type = "<voice>\(staff)</voice><type>\(value.type)</type>\(value.dotted ? "<dot/>" : "")<staff>\(staff)</staff>"
        if segment.pitches.isEmpty { return "<note><rest/>\(tail)\(type)</note>\n" }

        let ties = (segment.tieStop ? "<tie type=\"stop\"/>" : "") + (segment.tieStart ? "<tie type=\"start\"/>" : "")
        let tied = (segment.tieStop ? "<tied type=\"stop\"/>" : "") + (segment.tieStart ? "<tied type=\"start\"/>" : "")
        let notations = tied.isEmpty ? "" : "<notations>\(tied)</notations>"
        var xml = ""
        for (index, pitch) in segment.pitches.enumerated() {
            let name = spell(pitch, fifths: fifths, spelling: segment.spellings[index])
            let alter = name.alter == 0 ? "" : "<alter>\(name.alter)</alter>"
            xml += "<note>\(index > 0 ? "<chord/>" : "")<pitch><step>\(letters[name.letter])</step>\(alter)"
            xml += "<octave>\(name.octave)</octave></pitch>\(tail)\(ties)\(type)\(notations)</note>\n"
        }
        return xml
    }

    static let letters = ["C", "D", "E", "F", "G", "A", "B"]
    /// The semitone of each letter above C.
    static let naturals = [0, 2, 4, 5, 7, 9, 11]
    private static let sharpOrder = [3, 0, 4, 1, 5, 2, 6]  // F C G D A E B

    /// What the key signature does to a letter (C = 0): 1 sharp, -1 flat, 0 nothing.
    static func keyAlter(_ letter: Int, fifths: Int) -> Int {
        if fifths > 0, sharpOrder.prefix(fifths).contains(letter) { return 1 }
        if fifths < 0, sharpOrder.suffix(-fifths).contains(letter) { return -1 }
        return 0
    }

    /// The written name of a pitch: notes of the key as the key writes them, other black keys
    /// by `spelling` (-1 flat, 1 sharp) or else sharp in sharp keys and flat in flat keys.
    /// `letter` is an index into `letters`.
    static func spell(_ pitch: Int, fifths: Int, spelling: Int?) -> (letter: Int, alter: Int, octave: Int) {
        let pitchClass = (pitch % 12 + 12) % 12
        let natural = naturals.firstIndex(of: pitchClass)
        let letter: Int
        var alter = 0
        if natural == nil, let spelling, spelling != 0 {
            alter = spelling
            letter = naturals.firstIndex(of: (pitchClass - alter + 12) % 12)!
        } else if let natural, spelling == 0 {
            letter = natural
        } else if let inKey = (0..<7).first(where: { (naturals[$0] + keyAlter($0, fifths: fifths) + 12) % 12 == pitchClass }) {
            letter = inKey
            alter = keyAlter(inKey, fifths: fifths)
        } else if let natural {
            letter = natural
        } else {
            alter = fifths < 0 ? -1 : 1
            letter = naturals.firstIndex(of: (pitchClass - alter + 12) % 12)!
        }
        return (letter, alter, (pitch - alter) / 12 - 1)
    }
}
