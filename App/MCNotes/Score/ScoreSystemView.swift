import MCNotesCore
import SwiftUI

/// One system of a `ScoreLayout`, at the size the layout gave it. The same view draws the score,
/// the editor, the incipits and the staves of the onboarding and empty screens.
///
/// Touches are located with `layout.hit(_:inSystem:)`, in this view's coordinate space.
struct ScoreSystemView: View {
    private let layout: ScoreLayout
    private let system: Int
    private let marks: ScoreMarks
    @Environment(\.colorSchemeContrast) private var contrast

    /// - Parameters:
    ///   - cursorUnit: the playback position in grid units; drawn if it is on this system.
    ///   - selection: the selected note: Fjord, ringed, with a pale column across the staves.
    ///   - sounding: notes drawn in Fjord.
    ///   - ghost: a faded notehead where the dragged (selected) note came from; the selected note
    ///     gets a label with its pitch.
    ///   - revealFraction: notes and rests are shown up to this fraction of the layout's bars.
    init(
        layout: ScoreLayout, system: Int, cursorUnit: Double? = nil, selection: PieceNote.ID? = nil,
        sounding: Set<PieceNote.ID> = [], ghost: (pitch: Int, unit: Int)? = nil, revealFraction: Double = 1
    ) {
        self.layout = layout
        self.system = system
        // A cursor on another system is none here: this system is not drawn again while it moves there.
        // The same for notes that sound on other systems.
        let cursor = cursorUnit.flatMap { layout.position(ofUnit: $0)?.system == system ? $0 : nil }
        marks = ScoreMarks(
            cursorUnit: cursor, selection: selection, sounding: sounding.filter { layout.frame(of: $0)?.system == system },
            ghost: ghost.map { ScoreMarks.Ghost(pitch: $0.pitch, unit: $0.unit) }, revealFraction: revealFraction)
    }

    var body: some View {
        var marks = marks
        marks.highContrast = contrast == .increased
        return SystemCanvas(layout: layout, system: system, marks: marks).equatable()
    }
}

/// Drawn again only when the layout, the system or the marks differ.
private struct SystemCanvas: View, Equatable {
    let layout: ScoreLayout
    let system: Int
    let marks: ScoreMarks

    static func == (a: SystemCanvas, b: SystemCanvas) -> Bool {
        a.layout.id == b.layout.id && a.system == b.system && a.marks == b.marks
    }

    var body: some View {
        let frame = layout.systems.indices.contains(system) ? layout.systems[system].frame : .zero
        let notes = layout.notes(inSystem: system)
        Canvas { context, _ in
            context.withCGContext { ScoreRenderer.draw(layout, system: system, in: $0, marks: marks) }
        }
        .frame(width: frame.width, height: frame.height)
        .accessibilityLabel(notes.isEmpty ? String(localized: "\(barsLabel), empty") : barsLabel)
        // VoiceOver finds every note of the system: "E5, quarter note, bar 2, beat 2, right hand".
        // Each where its notehead is drawn, so touching the score finds it.
        .accessibilityChildren {
            ZStack {
                ForEach(notes) { note in
                    let rect = layout.frame(of: note.id).flatMap { $0.system == system ? $0.rect : nil } ?? .zero
                    Rectangle()
                        .frame(width: max(rect.width, 1), height: max(rect.height, 1))
                        .accessibilityLabel(NoteWords.spoken(note, fifths: layout.fifths, time: layout.time))
                        .accessibilityAddTraits(note.id == marks.selection ? .isSelected : [])
                        .position(x: rect.midX, y: rect.midY)
                }
            }
        }
    }

    /// "Bars 1 to 4"; the system that opens the piece also says the key and the metre, as the notation does.
    private var barsLabel: String {
        guard layout.systems.indices.contains(system) else { return "" }
        let bars = layout.systems[system].bars
        let label = bars.count == 1
            ? String(localized: "Bar \(bars.lowerBound + 1)") : String(localized: "Bars \(bars.lowerBound + 1) to \(bars.upperBound)")
        guard bars.lowerBound == 0 else { return label }
        return "\(label), \(NoteWords.spoken(KeyName.major(layout.fifths))), \(NoteWords.spoken(layout.time))"
    }
}

/// How a note is said in words: by VoiceOver on every score, and in the editor's inspector.
enum NoteWords {
    /// "quarter note"
    static func value(_ duration: Int) -> String {
        switch duration {
        case 16: String(localized: "whole note")
        case 12: String(localized: "dotted half note")
        case 8: String(localized: "half note")
        case 6: String(localized: "dotted quarter note")
        case 4: String(localized: "quarter note")
        case 3: String(localized: "dotted eighth note")
        case 2: String(localized: "eighth note")
        case 1: String(localized: "sixteenth note")
        default:
            duration % 4 == 0 ? String(localized: "\(duration / 4) quarter notes long") : String(localized: "\(duration) sixteenths long")
        }
    }

    /// The bar a note starts in, counted from 1.
    static func bar(_ note: PieceNote, time: TimeSignature) -> Int { note.start / time.unitsPerBar + 1 }

    /// The beat a note starts on, counted from 1: "2", "2.5".
    static func beat(_ note: PieceNote, time: TimeSignature) -> String {
        (Double(note.start % time.unitsPerBar) / (16 / Double(time.beatUnit)) + 1).formatted()
    }

    /// The tones with a sign, in words. Another language has a word of its own for each.
    private static let tones = [
        "C♯": String(localized: "C sharp"), "D♯": String(localized: "D sharp"), "E♯": String(localized: "E sharp"),
        "F♯": String(localized: "F sharp"), "G♯": String(localized: "G sharp"), "A♯": String(localized: "A sharp"),
        "B♯": String(localized: "B sharp"), "C♭": String(localized: "C flat"), "D♭": String(localized: "D flat"),
        "E♭": String(localized: "E flat"), "F♭": String(localized: "F flat"), "G♭": String(localized: "G flat"),
        "A♭": String(localized: "A flat"), "B♭": String(localized: "B flat"),
    ]

    /// A pitch or key name with its sign in words: "F sharp 4", "B flat major".
    static func spoken(_ name: String) -> String {
        guard let sign = name.firstIndex(where: { $0 == "♯" || $0 == "♭" }), let tone = tones[String(name[...sign])] else { return name }
        let rest = name[name.index(after: sign)...].trimmingCharacters(in: .whitespaces)
        return rest.isEmpty || rest.hasPrefix("-") ? tone + rest : tone + " " + rest
    }

    /// "8 bars"
    static func bars(_ count: Int) -> String { String(localized: "\(count) bars") }

    /// "3 4 time"
    static func spoken(_ time: TimeSignature) -> String { String(localized: "\(time.beats) \(time.beatUnit) time") }

    /// "E5, quarter note, bar 2, beat 2, right hand"
    static func spoken(_ note: PieceNote, fifths: Int, time: TimeSignature) -> String {
        let pitch = spoken(Piece.pitchName(note.pitch, fifths: fifths, spelling: note.spelling))
        return String(localized: "\(pitch), \(value(note.duration)), bar \(bar(note, time: time)), beat \(beat(note, time: time)), \(hand(note.hand))")
    }

    /// "right hand"
    static func hand(_ hand: Hand) -> String {
        hand == .left ? String(localized: "left hand") : String(localized: "right hand")
    }
}

extension Sequence<PieceNote> {
    /// The notes that sound at a playback position (in grid units).
    func sounding(at position: Double) -> Set<PieceNote.ID> {
        Set(lazy.filter { Double($0.start) <= position && position < Double($0.start + $0.duration) }.map(\.id))
    }
}

extension TimeSignature {
    /// Where the cursor is drawn for a playback position. Reduce Motion: it steps from beat to beat instead of gliding.
    func cursorUnit(_ position: Double, reduceMotion: Bool) -> Double {
        guard reduceMotion else { return position }
        let beat = 16 / Double(beatUnit)
        return (position / beat).rounded(.down) * beat
    }
}

#if DEBUG
extension Piece {
    /// The opening of "First Snow" from the design mockups, for previews.
    static var preview: Piece {
        let bars = [
            ["D5:4 B4:2 D5:2 G5:8", "G2:2 D3:2 B3:2 D3:2 G3:2 D3:2 B3:2 D3:2"],
            ["F#5:4 E5:4 B4:8", "E2:2 B2:2 G3:2 B2:2 E3:2 B2:2 G3:2 B2:2"],
            ["E5:2 D5:2 C5:2 E5:2 G5:6 F#5:2", "C3:2 G3:2 C4:2 G3:2 E3:2 G3:2 C4:2 G3:2"],
            ["F#5:6 E5:2 D5:8", "D3:2 A3:2 D4:2 A3:2 F#3:2 A3:2 D4:2 A3:2"],
        ]
        let semitones: [Character: Int] = ["C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11]
        var notes: [PieceNote] = []
        for (bar, hands) in bars.enumerated() {
            for (hand, voice) in zip([Hand.right, .left], hands) {
                var start = bar * 16
                for token in voice.split(separator: " ") {
                    let parts = token.split(separator: ":"), name = parts[0], duration = Int(parts[1])!
                    let pitch = 12 * (name.last!.wholeNumberValue! + 1) + semitones[name.first!]! + (name.contains("#") ? 1 : 0)
                    notes.append(PieceNote(pitch: pitch, start: start, duration: duration, hand: hand))
                    start += duration
                }
            }
        }
        return Piece(title: "First Snow", bpm: 72, fifths: 1, notes: notes)
    }
}

#Preview("Grand staff, two systems") {
    let piece = Piece.preview
    let layout = ScoreLayout(
        piece: piece, width: 361, barsPerSystem: 2,
        style: ScoreStyle(staffSpace: StaffSpace.readingCompact, showBarNumbers: true, showTempo: true))
    let selected = piece.notes.first { $0.start == 20 && $0.hand == .right }
    return ScrollView {
        VStack(spacing: 0) {
            ForEach(layout.systems.indices, id: \.self) { index in
                ScoreSystemView(
                    layout: layout, system: index, cursorUnit: 38, selection: selected?.id,
                    sounding: Set(piece.notes.filter { $0.start <= 38 && 38 < $0.start + $0.duration }.map(\.id)),
                    ghost: (pitch: 79, unit: 20))
            }
        }
        .padding(.horizontal, Spacing.cardMargin)
    }
    .background(.paper)
}

#Preview("Incipit, single staff") {
    let layout = ScoreLayout(
        piece: .preview, width: 329, barsPerSystem: 2,
        style: ScoreStyle(staffSpace: StaffSpace.incipit, singleStaff: true), barRange: 0..<2)
    return VStack(spacing: Spacing.s16) {
        ScoreSystemView(layout: layout, system: 0)
        Image(uiImage: ScoreRenderer.image(layout))
    }
    .padding(Spacing.s16)
    .background(.paper)
}
#endif
