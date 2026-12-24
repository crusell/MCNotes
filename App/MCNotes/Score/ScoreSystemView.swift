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
        let cursor = cursorUnit.flatMap { layout.position(ofUnit: $0)?.system == system ? $0 : nil }
        marks = ScoreMarks(
            cursorUnit: cursor, selection: selection, sounding: sounding,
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
        .accessibilityLabel(barsLabel + (notes.isEmpty ? ", empty" : ""))
        // VoiceOver finds every note of the system: "E5, quarter note, bar 2, beat 2, right hand".
        .accessibilityChildren {
            ForEach(notes) { note in
                Rectangle()
                    .accessibilityLabel(Self.label(note, fifths: layout.fifths, time: layout.time))
                    .accessibilityAddTraits(note.id == marks.selection ? .isSelected : [])
            }
        }
    }

    private var barsLabel: String {
        guard layout.systems.indices.contains(system) else { return "" }
        let bars = layout.systems[system].bars
        return bars.count == 1 ? "Bar \(bars.lowerBound + 1)" : "Bars \(bars.lowerBound + 1) to \(bars.upperBound)"
    }

    static func label(_ note: PieceNote, fifths: Int, time: TimeSignature) -> String {
        let pitch = Piece.pitchName(note.pitch, fifths: fifths, spelling: note.spelling)
            .replacingOccurrences(of: "♯", with: " sharp ").replacingOccurrences(of: "♭", with: " flat ")
        let values = [
            16: "whole note", 12: "dotted half note", 8: "half note", 6: "dotted quarter note", 4: "quarter note",
            3: "dotted eighth note", 2: "eighth note", 1: "sixteenth note",
        ]
        let value = values[note.duration]
            ?? (note.duration % 4 == 0 ? "\(note.duration / 4) quarter notes long" : "\(note.duration) sixteenths long")
        let unitsPerBar = time.unitsPerBar
        let beat = Double(note.start % unitsPerBar) / (16 / Double(time.beatUnit)) + 1
        return "\(pitch), \(value), bar \(note.start / unitsPerBar + 1), beat \(beat.formatted()), "
            + (note.hand == .right ? "right hand" : "left hand")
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
