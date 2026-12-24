import CoreGraphics
import Foundation

/// A piece laid out as systems of positioned drawing items. Pure geometry: the same layout is drawn
/// on screen, into incipit images and into the PDF.
///
/// Each staff is one voice, as in the MusicXML export: notes that start together form a chord, and a
/// chord ends where the next one starts.
public struct ScoreLayout {
    public let systems: [ScoreSystem]
    public let size: CGSize
    public let style: ScoreStyle
    /// The grid units that the laid out bars cover.
    public let units: Range<Int>
    /// The key and the metre of the piece, for naming its notes.
    public let fifths: Int
    public let time: TimeSignature
    /// Differs for every layout that is made: a cheap way to tell that a view shows the same one.
    public let id = UUID()

    private let unitsPerBar: Int
    /// Per system: the notes whose (first) notehead is on it, in the order of the piece.
    private let notes: [[PieceNote]]
    private let barsPerSystem: Int
    private let staves: [Staff]
    /// Per bar: where each onset and the end of the bar are, for mapping between time and x.
    private let stops: [[Stop]]
    private let places: [PieceNote.ID: Place]
    /// Per system: the centre of every notehead, tied continuations included.
    private let heads: [[(note: PieceNote.ID, center: CGPoint)]]

    struct Staff {
        let hand: Hand
        let bass: Bool
        /// The diatonic step (octave * 7 + letter, C = 0) of the top line: F5, or A3 in the bass clef.
        var topStep: Int { bass ? 26 : 38 }
    }

    private struct Stop {
        let unit: Int
        let x: Double
    }

    private struct Place {
        let system: Int
        let rect: CGRect
        let hand: Hand
    }

    /// A chord or rest of one writable value.
    struct Chord {
        var start: Int  // grid units from the start of the piece
        var value: Int  // index into `MusicXML.values`
        var notes: [PieceNote]  // by pitch; empty = rest
        var tieStart = false
        var tieStop = false

        var length: Int { MusicXML.values[value].steps }
        var dotted: Bool { MusicXML.values[value].dotted }
        /// The undotted value in grid units: 16 whole, 8 half, 4 quarter, 2 eighth, 1 sixteenth.
        var base: Int { dotted ? length * 2 / 3 : length }
        var isRest: Bool { notes.isEmpty }
    }

    private struct Head {
        let note: PieceNote
        let step: Int
        var accidental: Glyph?
        var column = 0  // accidentals of a chord that would collide go in columns further left
        var dx = 0.0  // a notehead of a second moves to the other side of the stem
    }

    private struct Event {
        let chord: Chord
        var heads: [Head]  // lowest first
        var x = 0.0  // centre of the noteheads
        var up = true  // stem direction

        var columns: Int { heads.filter { $0.accidental != nil }.map { $0.column + 1 }.max() ?? 0 }
        var low: Int { heads.first!.step }
        var high: Int { heads.last!.step }
    }

    private struct OpenTie {
        let x: Double
        let y: Double
        let up: Bool
        let note: PieceNote.ID
        let unit: Int
    }

    /// One staff's notes as bars of chords and rests: split at barlines and into writable values, with ties.
    static func chords(_ notes: [PieceNote], barCount: Int, time: TimeSignature) -> [[Chord]] {
        let byStart = Dictionary(grouping: notes, by: \.start).mapValues { $0.sorted { $0.pitch < $1.pitch } }
        let bars = MusicXML.bars(
            notes.map { QuantizedNote(start: $0.start, duration: $0.duration, pitch: $0.pitch, spelling: $0.spelling) },
            barCount: barCount, unitsPerBar: time.unitsPerBar, group: time.unitsPerGroup)
        var current: [PieceNote] = []
        return bars.enumerated().map { bar, segments in
            var position = bar * time.unitsPerBar
            return segments.map { segment in
                defer { position += MusicXML.values[segment.value].steps }
                if !segment.pitches.isEmpty, !segment.tieStop { current = byStart[position] ?? [] }
                return Chord(
                    start: position, value: segment.value, notes: segment.pitches.isEmpty ? [] : current,
                    tieStart: segment.tieStart, tieStop: segment.tieStop)
            }
        }
    }

    /// The diatonic step (octave * 7 + letter, C = 0) a pitch is written on, and its accidental.
    private static func step(_ pitch: Int, fifths: Int, spelling: Int?) -> (step: Int, alter: Int) {
        let name = MusicXML.spell(pitch, fifths: fifths, spelling: spelling)
        return (name.octave * 7 + name.letter, name.alter)
    }

    /// - Parameters:
    ///   - width: of every system, in points.
    ///   - barsPerSystem: every bar gets the same width, also on a last system with fewer bars.
    ///   - barRange: the bars to lay out; nil = the whole piece. May go past the end of the piece
    ///     (empty bars), as for the empty staff of the library.
    public init(piece: Piece, width: Double, barsPerSystem: Int, style: ScoreStyle, barRange: Range<Int>? = nil) {
        let sp = style.staffSpace, m = style.metrics
        let upb = piece.unitsPerBar
        let perSystem = max(1, barsPerSystem)
        let first = max(0, barRange?.lowerBound ?? 0)
        let bars = first..<max(first + 1, barRange?.upperBound ?? piece.barCount)
        let right = piece.notes.filter { $0.hand == .right }, left = piece.notes.filter { $0.hand == .left }

        let staves: [Staff]
        if !style.singleStaff {
            staves = [Staff(hand: .right, bass: false), Staff(hand: .left, bass: true)]
        } else if right.isEmpty, !left.isEmpty {
            staves = [Staff(hand: .left, bass: true)]
        } else {
            staves = [Staff(hand: .right, bass: false)]
        }
        let chords = staves.map {
            Self.chords($0.hand == .right ? right : left, barCount: max(piece.barCount, bars.upperBound), time: piece.time)
        }

        let headWidth = m.width(.noteheadBlack) * sp, stemWidth = m.stem * sp
        let fontSize = 4 * sp
        let x0 = style.singleStaff ? 0.5 : 1.8 * sp, x1 = width - 0.75
        let beamGroup = piece.time.beatUnit == 8 ? 6 : (piece.time.beats == 3 ? 12 : 8)

        // Where each note is written, worked out once: the margins and the noteheads both need it.
        var steps: [PieceNote.ID: (step: Int, alter: Int)] = [:]
        func written(_ note: PieceNote) -> (step: Int, alter: Int) {
            if let known = steps[note.id] { return known }
            let found = Self.step(note.pitch, fifths: piece.fifths, spelling: note.spelling)
            steps[note.id] = found
            return found
        }

        var systems: [ScoreSystem] = []
        var allStops: [[Stop]] = []
        var places: [PieceNote.ID: Place] = [:]
        var allHeads: [[(note: PieceNote.ID, center: CGPoint)]] = []
        var systemY = 0.0

        for systemStart in stride(from: bars.lowerBound, to: bars.upperBound, by: perSystem) {
            let systemBars = systemStart..<min(systemStart + perSystem, bars.upperBound)
            let showTempo = style.showTempo && systemStart == 0
            let showNumber = style.showBarNumbers && systemStart > 0
            let showTime = systemStart == 0
            let tempoHead = max(0.8 * sp, 6.4)  // the staff space of the small note in the tempo mark

            // Vertical: margins grow with the notes above and below each staff.
            let reach: [(above: Double, below: Double)] = staves.indices.map { s in
                let steps = systemBars.flatMap { chords[s][$0] }.flatMap(\.notes).map { written($0).step }
                let top = staves[s].topStep
                return (Double(max(0, (steps.max() ?? top) - top)) / 2, Double(max(0, top - 8 - (steps.min() ?? top))) / 2)
            }
            var topMargin = max(style.singleStaff ? 2.6 : 3, reach[0].above + 2)
            if showNumber { topMargin = max(topMargin, 3.4) }
            if showTempo { topMargin = max(topMargin, 2.6 + m.boxes[.metNoteQuarterUp]!.maxY * tempoHead / sp + 0.6) }
            var tops = [topMargin * sp]
            if staves.count == 2 { tops.append(tops[0] + (4 + max(6.5, reach[0].below + reach[1].above + 3)) * sp) }
            let staffBottom = tops.last! + 4 * sp
            let height = staffBottom + max(style.singleStaff ? 2 : 3, reach.last!.below + 2) * sp

            var items: [ScoreItem] = []
            var music: [ScoreItem] = []  // drawn after the staff
            var heads: [(note: PieceNote.ID, center: CGPoint)] = []
            var openTies = [[Int: OpenTie]](repeating: [:], count: staves.count)

            func glyph(_ glyph: Glyph, x: Double, y: Double, note: PieceNote.ID? = nil, unit: Int?) {
                let item = ScoreItem.glyph(glyph.codePoint, at: CGPoint(x: x, y: y), size: fontSize, note: note, unit: unit)
                if unit == nil { items.append(item) } else { music.append(item) }
            }
            func line(_ xa: Double, _ ya: Double, _ xb: Double, _ yb: Double, _ width: Double, _ kind: ScoreLineKind,
                      note: PieceNote.ID? = nil, unit: Int? = nil) {
                let item = ScoreItem.line(
                    from: CGPoint(x: xa, y: ya), to: CGPoint(x: xb, y: yb), width: width, kind: kind, note: note, unit: unit)
                if unit == nil { items.append(item) } else { music.append(item) }
            }

            // Horizontal: clef, key and time signature, then bars of equal width.
            var barsX = x0 + 4.0 * sp
            let keyX = barsX
            if piece.fifths != 0 { barsX += (1.05 * Double(abs(piece.fifths)) + 0.4) * sp }
            let timeX = barsX
            let timeDigits = [piece.time.beats, piece.time.beatUnit].map { number in
                String(number).compactMap(\.wholeNumberValue).map { Glyph.digits[$0] }
            }
            let timeWidths = timeDigits.map { $0.reduce(0) { $0 + m.width($1) * sp } }
            let timeRoom = max(2.3 * sp, timeWidths.max()! + 0.5 * sp)
            if showTime { barsX += timeRoom }
            barsX += 0.3 * sp
            let barWidth = (x1 - barsX) / Double(perSystem)
            let xEnd = barsX + barWidth * Double(systemBars.count)
            let thin = m.thinBarline * sp

            for top in tops {
                for i in 0..<5 { line(x0, top + Double(i) * sp, xEnd, top + Double(i) * sp, m.staffLine * sp, .staff) }
            }
            line(x0, tops[0], x0, staffBottom, thin, .barline)
            if staves.count == 2 {
                // The brace glyph is four staff spaces tall at the normal size; scale it to the system.
                let scale = (staffBottom - tops[0]) / (4 * sp)
                items.append(.glyph(
                    Glyph.brace.codePoint, at: CGPoint(x: x0 - 0.4 * sp - m.width(.brace) * sp * scale, y: staffBottom),
                    size: fontSize * scale, note: nil, unit: nil))
            }
            for (s, staff) in staves.enumerated() {
                // The clef's origin sits on its line: G4 for the treble clef, F3 for the bass clef.
                glyph(staff.bass ? .fClef : .gClef, x: x0 + 0.5 * sp, y: tops[s] + (staff.bass ? 1 : 3) * sp, unit: nil)
                // Where the signs go in the treble clef; one line lower in the bass clef.
                let sharpSteps = [38, 35, 39, 36, 33, 37, 34], flatSteps = [34, 37, 33, 36, 32, 35, 31]
                for i in 0..<abs(piece.fifths) {
                    let step = (piece.fifths > 0 ? sharpSteps : flatSteps)[i]
                    glyph(piece.fifths > 0 ? .accidentalSharp : .accidentalFlat,
                          x: keyX + 1.05 * Double(i) * sp, y: tops[s] + (Double(38 - step) / 2 + (staff.bass ? 1 : 0)) * sp, unit: nil)
                }
                if showTime {
                    for (row, digits) in timeDigits.enumerated() {
                        var x = timeX + (timeRoom - 0.3 * sp - timeWidths[row]) / 2
                        for digit in digits {
                            glyph(digit, x: x, y: tops[s] + Double(1 + 2 * row) * sp, unit: nil)
                            x += m.width(digit) * sp
                        }
                    }
                }
            }
            if showTempo {
                let x = x0 + 0.6 * sp, y = tops[0] - 2.6 * sp
                items.append(.glyph(
                    Glyph.metNoteQuarterUp.codePoint, at: CGPoint(x: x - m.width(.noteheadBlack) * tempoHead / 2, y: y),
                    size: 4 * tempoHead, note: nil, unit: nil))
                items.append(.text(
                    "= \(Int(piece.bpm.rounded()))", at: CGPoint(x: x + 1.5 * tempoHead, y: y + 0.45 * tempoHead),
                    size: max(11.5, 1.55 * sp), style: .tempo))
            }
            if showNumber {
                items.append(.text(
                    String(systemStart + 1), at: CGPoint(x: x0, y: tops[0] - 2.1 * sp), size: max(9.5, 1.3 * sp),
                    style: .barNumber))
            }

            func tie(from xa: Double, to xb: Double, y: Double, up: Bool, note: PieceNote.ID, unit: Int) {
                let d = up ? -1.0 : 1.0
                let xb = max(xb, xa + sp), y = y + d * 0.55 * sp
                let rise = min(1.1 * sp, max(0.45 * sp, 0.12 * (xb - xa)))
                let path = CGMutablePath()
                path.move(to: CGPoint(x: xa, y: y))
                path.addQuadCurve(to: CGPoint(x: xb, y: y), control: CGPoint(x: (xa + xb) / 2, y: y + d * 2 * rise))
                path.addQuadCurve(
                    to: CGPoint(x: xa, y: y),
                    control: CGPoint(x: (xa + xb) / 2, y: y + d * 2 * (rise - m.tieMidpoint * sp)))
                path.closeSubpath()
                music.append(.path(path, note: note, unit: unit))
            }

            for bar in systemBars {
                let barX = barsX + Double(bar - systemBars.lowerBound) * barWidth
                let barStart = bar * upb

                // Accidentals: a sign is written when a note differs from what its line or space has in this bar so far.
                var events: [[Event]] = staves.indices.map { s in
                    var alters: [Int: Int] = [:]
                    return chords[s][bar].map { chord in
                        var heads = chord.notes.map { note -> Head in
                            let (step, alter) = written(note)
                            var accidental: Glyph?
                            if !chord.tieStop {
                                if alter != alters[step] ?? MusicXML.keyAlter(step % 7, fifths: piece.fifths) {
                                    accidental = alter > 0 ? .accidentalSharp : alter < 0 ? .accidentalFlat : .accidentalNatural
                                }
                                alters[step] = alter
                            }
                            return Head(note: note, step: step, accidental: accidental)
                        }.sorted { $0.step < $1.step }
                        var lowest: [Int] = []  // per column, from the top of the chord down
                        for i in heads.indices.reversed() where heads[i].accidental != nil {
                            let column = lowest.firstIndex { $0 - heads[i].step >= 6 } ?? lowest.count
                            if column == lowest.count { lowest.append(heads[i].step) } else { lowest[column] = heads[i].step }
                            heads[i].column = column
                        }
                        return Event(chord: chord, heads: heads)
                    }
                }

                // Spacing: every onset of either staff gets an x; longer values get more room, but less than in proportion.
                var onsets: [Int: Int] = [0: 0]  // unit in the bar -> columns of accidentals before it
                for event in events.joined() {
                    onsets[event.chord.start - barStart] = max(onsets[event.chord.start - barStart] ?? 0, event.columns)
                }
                let times = onsets.keys.sorted()
                let leftPad = (1.5 + 0.9 * Double(onsets[0]!)) * sp, inner = barWidth - leftPad - 0.5 * sp
                var cumulative = [0.0]
                for (i, time) in times.enumerated() {
                    let next = i + 1 < times.count ? times[i + 1] : upb
                    let accidentalRoom = i + 1 < times.count ? 0.45 * Double(onsets[next]!) : 0
                    cumulative.append(cumulative[i] + pow(Double(next - time), 0.55) + accidentalRoom)
                }
                var xOfOnset: [Int: Double] = [:]
                for (i, time) in times.enumerated() { xOfOnset[time] = barX + leftPad + inner * cumulative[i] / cumulative.last! }
                allStops.append(times.map { Stop(unit: barStart + $0, x: xOfOnset[$0]!) }
                    + [Stop(unit: barStart + upb, x: barX + leftPad + inner)])

                // Barline; the last bar of the piece ends with a thin and a thick line.
                if style.showFinalBarline, bar == piece.barCount - 1, !piece.notes.isEmpty {
                    let thick = m.thickBarline * sp, end = barX + barWidth
                    line(end - thick / 2, tops[0], end - thick / 2, staffBottom, thick, .stem)
                    let x = end - thick - m.barlineSeparation * sp - thin / 2
                    line(x, tops[0], x, staffBottom, thin, .stem)
                } else {
                    line(barX + barWidth, tops[0], barX + barWidth, staffBottom, thin, .barline)
                }

                for s in staves.indices {
                    let staff = staves[s], top = tops[s], middle = staff.topStep - 4
                    func y(_ step: Int) -> Double { top + Double(staff.topStep - step) * sp / 2 }

                    if events[s].allSatisfy(\.chord.isRest) {
                        // An empty bar has one whole rest in the middle, whatever the time signature.
                        glyph(.restWhole, x: barX + barWidth / 2 - m.width(.restWhole) * sp / 2, y: top + sp, unit: barStart)
                        continue
                    }

                    // Beams join eighths and sixteenths that follow each other within a beat group;
                    // groups with sixteenths are split at every quarter.
                    func runs(_ range: Range<Int>, by group: Int) -> [Range<Int>] {
                        func beamable(_ i: Int) -> Bool { !events[s][i].chord.isRest && events[s][i].chord.base <= 2 }
                        func key(_ i: Int) -> Int { (events[s][i].chord.start - barStart) / group }
                        var result: [Range<Int>] = [], i = range.lowerBound
                        while i < range.upperBound {
                            var j = i
                            if beamable(i) { while j + 1 < range.upperBound, beamable(j + 1), key(j + 1) == key(i) { j += 1 } }
                            if j > i { result.append(i..<j + 1) }
                            i = j + 1
                        }
                        return result
                    }
                    let groups = runs(events[s].indices, by: beamGroup).flatMap { run in
                        piece.time.beatUnit != 8 && events[s][run].contains { $0.chord.base == 1 } ? runs(run, by: 4) : [run]
                    }

                    // Stems point away from the note furthest from the middle line; a beamed group agrees on one direction.
                    for i in events[s].indices where !events[s][i].chord.isRest {
                        events[s][i].up = events[s][i].high - middle < middle - events[s][i].low
                    }
                    for group in groups {
                        let balance = events[s][group].reduce(0) { $0 + $1.high + $1.low - 2 * middle }
                        for i in group { events[s][i].up = balance < 0 }
                    }

                    func stemX(_ event: Event) -> Double {
                        event.up
                            ? event.x - headWidth / 2 + m.stemUpSE.x * sp - stemWidth / 2
                            : event.x - headWidth / 2 + m.stemDownNW.x * sp + stemWidth / 2
                    }
                    func stemStart(_ event: Event) -> Double {
                        event.up ? y(event.low) - m.stemUpSE.y * sp : y(event.high) - m.stemDownNW.y * sp
                    }

                    for i in events[s].indices {
                        events[s][i].x = xOfOnset[events[s][i].chord.start - barStart]!
                        let chord = events[s][i].chord, x = events[s][i].x

                        if chord.isRest {
                            let rest: Glyph = chord.base >= 16 ? .restWhole : chord.base >= 8 ? .restHalf
                                : chord.base >= 4 ? .restQuarter : chord.base >= 2 ? .rest8th : .rest16th
                            let width = m.width(rest) * sp
                            // The whole rest hangs from the fourth line; the others are placed on the middle line.
                            glyph(rest, x: x - width / 2, y: top + (rest == .restWhole ? 1 : 2) * sp, unit: chord.start)
                            if chord.dotted { glyph(.augmentationDot, x: x + width / 2 + 0.3 * sp, y: top + 1.5 * sp, unit: chord.start) }
                            continue
                        }

                        let headGlyph: Glyph = chord.base >= 16 ? .noteheadWhole : chord.base >= 8 ? .noteheadHalf : .noteheadBlack
                        let width = m.width(headGlyph) * sp
                        let up = events[s][i].up

                        // Seconds: every other notehead of a cluster goes to the far side of the stem.
                        var moved = false
                        let order = up ? Array(events[s][i].heads.indices) : Array(events[s][i].heads.indices.reversed())
                        for (n, h) in order.enumerated() where n > 0 {
                            let close = abs(events[s][i].heads[h].step - events[s][i].heads[order[n - 1]].step) <= 1
                            moved = close && !moved
                            if moved { events[s][i].heads[h].dx = (up ? 1 : -1) * (width - stemWidth) }
                        }
                        let event = events[s][i]
                        let leftEdge = x - width / 2 + min(0, event.heads.map(\.dx).min()!)
                        let rightEdge = x + width / 2 + max(0, event.heads.map(\.dx).max()!)

                        let extra = m.legerExtension * sp
                        for step in stride(from: staff.topStep + 2, through: max(event.high, staff.topStep), by: 2) {
                            line(leftEdge - extra, y(step), rightEdge + extra, y(step), m.legerLine * sp, .ledger, unit: chord.start)
                        }
                        for step in stride(from: staff.topStep - 10, through: min(event.low, staff.topStep - 8), by: -2) {
                            line(leftEdge - extra, y(step), rightEdge + extra, y(step), m.legerLine * sp, .ledger, unit: chord.start)
                        }

                        for (n, head) in event.heads.enumerated() {
                            let id = head.note.id, headX = x - width / 2 + head.dx, headY = y(head.step)
                            music.append(.notehead(
                                headGlyph.codePoint, at: CGPoint(x: headX, y: headY), size: fontSize, note: id, unit: chord.start))
                            heads.append((id, CGPoint(x: headX + width / 2, y: headY)))
                            if places[id] == nil {
                                places[id] = Place(
                                    system: systems.count, rect: CGRect(x: headX, y: headY - sp / 2, width: width, height: sp),
                                    hand: staff.hand)
                            }
                            if let accidental = head.accidental {
                                glyph(accidental,
                                      x: leftEdge - 0.2 * sp - m.width(accidental) * sp - 1.1 * sp * Double(head.column),
                                      y: headY, note: id, unit: chord.start)
                            }
                            if chord.dotted {
                                // A dot never sits on a line: it moves up into the space.
                                let onLine = (head.step - staff.topStep) % 2 == 0
                                glyph(.augmentationDot, x: rightEdge + 0.35 * sp, y: onLine ? headY - sp / 2 : headY, note: id, unit: chord.start)
                            }

                            // Ties curve away from the stem; in a chord the upper half curves up.
                            let tieUp = event.heads.count == 1 ? !up : n >= event.heads.count / 2
                            if chord.tieStop {
                                let end = headX - 0.1 * sp
                                if let open = openTies[s].removeValue(forKey: head.note.pitch) {
                                    tie(from: open.x, to: end, y: headY, up: open.up, note: id, unit: open.unit)
                                } else {
                                    // The tie comes from the system before.
                                    tie(from: max(barsX, end - 2.5 * sp), to: end, y: headY, up: tieUp, note: id, unit: chord.start)
                                }
                            }
                            if chord.tieStart {
                                openTies[s][head.note.pitch] = OpenTie(
                                    x: headX + width + 0.1 * sp, y: headY, up: tieUp, note: id, unit: chord.start)
                            }
                        }

                        guard chord.base < 16, !groups.contains(where: { $0.contains(i) }) else { continue }
                        let stem = stemX(event), middleY = top + 2 * sp
                        // A stem is 3.5 staff spaces long and reaches at least the middle line.
                        let tip = up ? min(y(event.high) - 3.5 * sp, middleY) : max(y(event.low) + 3.5 * sp, middleY)
                        let id = event.heads[0].note.id
                        line(stem, stemStart(event), stem, tip, stemWidth, .stem, note: id, unit: chord.start)
                        if chord.base <= 2 {
                            let flag: Glyph = chord.base == 2 ? (up ? .flag8thUp : .flag8thDown) : (up ? .flag16thUp : .flag16thDown)
                            glyph(flag, x: stem - stemWidth / 2, y: tip, note: id, unit: chord.start)
                        }
                    }

                    for range in groups {
                        let group = Array(events[s][range])
                        let up = group[0].up, d = up ? 1.0 : -1.0
                        func tip(_ event: Event) -> Double { up ? y(event.high) - 3.4 * sp : y(event.low) + 3.4 * sp }
                        let xa = stemX(group[0]), xb = stemX(group.last!)
                        // The beam leans half as much as the notes, at most one staff space, and leaves every stem 2.7 spaces.
                        let lean = max(-sp, min(sp, (tip(group.last!) - tip(group[0])) * 0.5))
                        var ya = tip(group[0])
                        func beamY(_ x: Double) -> Double { ya + lean * (x - xa) / (xb - xa) }
                        var shift = 0.0
                        for event in group {
                            let need = up ? y(event.high) - 2.7 * sp : y(event.low) + 2.7 * sp
                            shift = max(shift, up ? beamY(stemX(event)) - need : need - beamY(stemX(event)))
                        }
                        ya += up ? -shift : shift

                        let unit = group.last!.chord.start  // a beam shows when its whole group is revealed
                        func beam(_ from: Double, _ to: Double, level: Double) {
                            let offset = d * level * (m.beam + m.beamSpacing) * sp, thickness = d * m.beam * sp
                            let (a, b) = (from - stemWidth / 2, to + stemWidth / 2)
                            let path = CGMutablePath()
                            path.addLines(between: [
                                CGPoint(x: a, y: beamY(from) + offset), CGPoint(x: b, y: beamY(to) + offset),
                                CGPoint(x: b, y: beamY(to) + offset + thickness), CGPoint(x: a, y: beamY(from) + offset + thickness),
                            ])
                            path.closeSubpath()
                            music.append(.path(path, note: nil, unit: unit))
                        }
                        for event in group {
                            let x = stemX(event)
                            line(x, stemStart(event), x, beamY(x) + d * 0.1 * sp, stemWidth, .stem,
                                 note: event.heads[0].note.id, unit: event.chord.start)
                        }
                        beam(xa, xb, level: 0)
                        // Sixteenths get a second beam to their neighbour, or a stub when they have none.
                        for (i, event) in group.enumerated() where event.chord.base == 1 {
                            let x = stemX(event)
                            if i + 1 < group.count, group[i + 1].chord.base == 1 {
                                beam(x, stemX(group[i + 1]), level: 1)
                            } else if !(i > 0 && group[i - 1].chord.base == 1) {
                                if i == 0 { beam(x, x + 0.9 * sp, level: 1) } else { beam(x - 0.9 * sp, x, level: 1) }
                            }
                        }
                    }
                }
            }

            // Ties that go on in the next system.
            for open in openTies.joined().map(\.value) {
                tie(from: open.x, to: xEnd, y: open.y, up: open.up, note: open.note, unit: open.unit)
            }

            systems.append(ScoreSystem(
                frame: CGRect(x: 0, y: systemY, width: width, height: height), items: items + music, bars: systemBars,
                staffTops: tops, staffBottom: staffBottom, barsX: barsX, barWidth: barWidth))
            allHeads.append(heads)
            systemY += height
        }

        self.systems = systems
        self.size = CGSize(width: width, height: systemY)
        self.style = style
        self.units = bars.lowerBound * upb..<bars.upperBound * upb
        self.unitsPerBar = upb
        self.fifths = piece.fifths
        self.time = piece.time
        self.notes = systems.indices.map { index in piece.notes.filter { places[$0.id]?.system == index } }
        self.barsPerSystem = perSystem
        self.staves = staves
        self.stops = allStops
        self.places = places
        self.heads = allHeads
    }

    private func stops(ofBar bar: Int) -> [Stop] { stops[bar - units.lowerBound / unitsPerBar] }
    private func system(ofBar bar: Int) -> Int { (bar - units.lowerBound / unitsPerBar) / barsPerSystem }

    /// Where a moment of the music is: the system and the x in it. For the playback cursor.
    /// Notes are at the centre of their heads. Nil outside the laid out bars.
    public func position(ofUnit unit: Double) -> (system: Int, x: Double)? {
        guard unit >= Double(units.lowerBound), unit <= Double(units.upperBound) else { return nil }
        let bar = min(Int(unit) / unitsPerBar, units.upperBound / unitsPerBar - 1)  // the very end belongs to the last bar
        let list = stops(ofBar: bar)
        let i = list.lastIndex { Double($0.unit) <= unit } ?? 0
        guard i + 1 < list.count else { return (system(ofBar: bar), list[i].x) }
        let fraction = (unit - Double(list[i].unit)) / Double(list[i + 1].unit - list[i].unit)
        return (system(ofBar: bar), list[i].x + (list[i + 1].x - list[i].x) * fraction)
    }

    /// The notehead of a note, in its system's space. A note split by a barline has the frame of its first part.
    public func frame(of note: PieceNote.ID) -> (system: Int, rect: CGRect)? {
        places[note].map { ($0.system, $0.rect) }
    }

    /// The notes that start on a system, in the order of the piece. For VoiceOver.
    public func notes(inSystem index: Int) -> [PieceNote] {
        notes.indices.contains(index) ? notes[index] : []
    }

    /// The hand, and so the staff, a laid out note is on.
    public func hand(of note: PieceNote.ID) -> Hand? { places[note]?.hand }

    /// The centre of a notehead for `pitch` (written as the key writes it) at a grid unit: for a drag ghost.
    /// `hand` picks the staff; nil = by pitch, middle C and up on the upper staff.
    public func point(pitch: Int, unit: Int, hand: Hand? = nil) -> (system: Int, point: CGPoint)? {
        guard let position = position(ofUnit: Double(unit)) else { return nil }
        let wanted = hand ?? (pitch >= 60 ? .right : .left)
        let s = staves.firstIndex { $0.hand == wanted } ?? 0
        let step = Self.step(pitch, fifths: fifths, spelling: nil).step
        let y = systems[position.system].staffTops[s] + Double(staves[s].topStep - step) * style.staffSpace / 2
        return (position.system, CGPoint(x: position.x, y: y))
    }

    /// What is at `point` (in the system's space): the nearest notehead within `reach` staff spaces,
    /// or else the staff position. Nil if there is no such system.
    public func hit(_ point: CGPoint, inSystem index: Int, reach: Double = 2) -> ScoreHit? {
        guard systems.indices.contains(index) else { return nil }
        let system = systems[index], sp = style.staffSpace
        func distance(_ center: CGPoint) -> Double { hypot(center.x - point.x, center.y - point.y) }
        if let nearest = heads[index].min(by: { distance($0.center) < distance($1.center) }), distance(nearest.center) <= reach * sp {
            return .note(nearest.note)
        }

        let s = system.staffTops.indices.min { abs(point.y - system.staffTops[$0] - 2 * sp) < abs(point.y - system.staffTops[$1] - 2 * sp) }!
        let step = max(0, staves[s].topStep - Int(((point.y - system.staffTops[s]) / (sp / 2)).rounded()))
        let letter = step % 7
        let pitch = 12 * (step / 7 + 1) + MusicXML.naturals[letter] + MusicXML.keyAlter(letter, fifths: fifths)

        let column = Int((point.x - system.barsX) / system.barWidth)
        let bar = system.bars.lowerBound + min(max(column, 0), system.bars.count - 1)
        let list = stops(ofBar: bar)
        let x = min(max(point.x, list[0].x), list.last!.x)
        let i = min(list.lastIndex { $0.x <= x } ?? 0, list.count - 2)
        let unit = Double(list[i].unit) + (x - list[i].x) / (list[i + 1].x - list[i].x) * Double(list[i + 1].unit - list[i].unit)
        return .staff(
            unit: min(Int(unit.rounded()), (bar + 1) * unitsPerBar - 1),
            pitch: min(max(pitch, Piece.pitchRange.lowerBound), Piece.pitchRange.upperBound),
            hand: staves[s].hand)
    }
}
