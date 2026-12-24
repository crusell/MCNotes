import MCNotesCore
import Observation
import SwiftUI
import UIKit

/// The piece being edited, the selection and every editing operation. All changes to the piece go
/// through the undo manager.
///
/// What the tools mean in the `Piece` model, where a note is a pitch with a start and a length on the grid:
/// - **Tie**: a tie joins two notes of one pitch into one sound, so the note becomes longer. If a note
///   of the same pitch and hand starts where it ends, the two become one note. Otherwise the note grows
///   by its own length, but not past the next note of the same pitch in that hand. The layout draws the
///   tie wherever the long note crosses a barline or has no single written value.
/// - **Rest**: the note is removed and nothing takes its place: its time becomes silence, which the
///   layout writes as rests. The grid has no gaps to close, so this is the same change as Delete.
/// - **Sharp, flat, natural**: the note keeps the line or space it is written on and gets that sign.
///   Where the sign would give a white key (flat on F or C, sharp on E or B), the model could only write
///   the neighbouring line, so that sign is not offered.
@MainActor
@Observable
final class EditorModel {
    enum Mode: Hashable {
        case select, add, erase
    }

    enum DragAxis {
        case pitch, time
    }

    /// A note being dragged: where it came from, for the ghost and the inspector.
    struct Drag: Equatable {
        var pitch: Int
        var start: Int
        var axis: DragAxis
        /// Semitones (after a long press) instead of steps of the key.
        var chromatic: Bool
    }

    private struct Snapshot {
        var piece: Piece
        var selection: PieceNote.ID?
    }

    private(set) var piece: Piece
    var selection: PieceNote.ID?
    var mode = Mode.select
    /// The length of the next added note, in grid units. The duration palette sets it.
    private(set) var insertDuration = 4
    private(set) var drag: Drag?
    private(set) var canUndo = false
    private(set) var canRedo = false
    /// Compact width: the bar the score shows.
    var page: Int? = 0

    @ObservationIgnored private let undoManager = UndoManager()
    @ObservationIgnored private let sound: (Int) -> Void
    @ObservationIgnored private var beforeDrag: Snapshot?

    /// - Parameter sound: plays a pitch; called for every pitch that is set.
    init(piece: Piece, sound: @escaping (Int) -> Void = { _ in }) {
        self.piece = piece
        self.sound = sound
    }

    var selected: PieceNote? {
        selection.flatMap { id in piece.notes.first { $0.id == id } }
    }

    // MARK: Selecting

    func select(_ id: PieceNote.ID) {
        selection = id
        if let selected { sound(selected.pitch) }
    }

    /// Compact width: shows the bar of the selected note.
    private func reveal() {
        guard let selected else { return }
        let bar = selected.start / piece.unitsPerBar
        if bar != page { withAnimation(UIAccessibility.isReduceMotionEnabled ? nil : .snappy) { page = bar } }
    }

    // MARK: Undo

    func undo() {
        undoManager.undo()
        afterUndo()
    }

    func redo() {
        undoManager.redo()
        afterUndo()
    }

    private func afterUndo() {
        if selected == nil { selection = nil }
        canUndo = undoManager.canUndo
        canRedo = undoManager.canRedo
        reveal()
    }

    private var snapshot: Snapshot { Snapshot(piece: piece, selection: selection) }

    /// Makes `old` what Undo returns to. Undoing registers the state it leaves, which is what Redo returns to.
    private func registerUndo(to old: Snapshot) {
        undoManager.registerUndo(withTarget: self) { model in
            MainActor.assumeIsolated {
                let current = model.snapshot
                model.piece = old.piece
                model.selection = old.selection
                model.registerUndo(to: current)
            }
        }
        if !undoManager.isUndoing, !undoManager.isRedoing {
            canUndo = true
            canRedo = false
        }
    }

    private func edit(_ change: (inout Piece) -> Void) {
        let before = snapshot
        change(&piece)
        if piece != before.piece { registerUndo(to: before) }
    }

    // MARK: Dragging a note

    func beginDrag(_ id: PieceNote.ID, axis: DragAxis, chromatic: Bool) {
        selection = id
        guard let selected else { return }
        beforeDrag = snapshot
        drag = Drag(pitch: selected.pitch, start: selected.start, axis: axis, chromatic: chromatic)
    }

    /// Moves the dragged note `steps` from where it came from: steps of the key, or semitones when chromatic.
    func dragPitch(steps: Int) {
        guard let drag, let selected else { return }
        let pitch = drag.chromatic
            ? min(max(drag.pitch + steps, Piece.pitchRange.lowerBound), Piece.pitchRange.upperBound)
            : KeyScale.pitch(from: drag.pitch, steps: steps, fifths: piece.fifths)
        guard pitch != selected.pitch else { return }
        piece.setPitch(selected.id, to: pitch)
        piece.setSpelling(selected.id, to: nil)
        sound(pitch)
    }

    func dragTime(toUnit unit: Int) {
        guard drag != nil, let selected, max(0, unit) != selected.start else { return }
        piece.move(selected.id, toStart: unit)
        sound(selected.pitch)
    }

    func endDrag() {
        if let beforeDrag, beforeDrag.piece != piece { registerUndo(to: beforeDrag) }
        beforeDrag = nil
        drag = nil
    }

    // MARK: Editing

    /// The semitone stepper. A black key is written as a sharp on the way up and as a flat on the way down.
    func nudge(_ semitones: Int) {
        guard let selected else { return }
        let pitch = selected.pitch + semitones
        guard Piece.pitchRange.contains(pitch) else { return }
        edit {
            $0.setPitch(selected.id, to: pitch)
            $0.setSpelling(selected.id, to: semitones > 0 ? 1 : -1)
        }
        sound(pitch)
    }

    /// A tap on the staff in Add mode.
    func add(pitch: Int, unit: Int, hand: Hand) {
        // Short notes go on their own grid, longer ones on the quarter.
        let grid = min(Self.value(of: insertDuration)?.base ?? 1, 4)
        let start = Int((Double(unit) / Double(grid)).rounded()) * grid
        edit { selection = $0.add(pitch: pitch, start: start, duration: insertDuration, hand: hand) }
        sound(pitch)
    }

    /// A tap on a key: in Add mode a new note after the selected one (or at the start of the bar in view),
    /// in Select mode the new pitch of the selected note.
    func keyTapped(_ pitch: Int) {
        sound(pitch)
        switch mode {
        case .add:
            let after = selected
            let start = after.map { $0.start + $0.duration } ?? (page ?? 0) * piece.unitsPerBar
            edit {
                selection = $0.add(
                    pitch: pitch, start: start, duration: insertDuration, hand: after?.hand ?? (pitch >= 60 ? .right : .left))
            }
            reveal()
        case .select:
            guard let selected else { return }
            edit {
                $0.setPitch(selected.id, to: pitch)
                $0.setSpelling(selected.id, to: nil)
            }
        case .erase:
            break
        }
    }

    /// Delete, the Rest key, and a tap on a note in Erase mode.
    func remove(_ id: PieceNote.ID) {
        edit { $0.remove(id) }
        if selection == id { selection = nil }
    }

    /// The length the duration palette shows: of the selected note, or of the next added one.
    var duration: Int { selected?.duration ?? insertDuration }

    /// A written value as its undotted length in grid units and whether it is dotted. Nil for other lengths.
    static func value(of duration: Int) -> (base: Int, dotted: Bool)? {
        if [16, 8, 4, 2, 1].contains(duration) { return (duration, false) }
        if [12, 6, 3].contains(duration) { return (duration * 2 / 3, true) }
        return nil
    }

    func setDuration(_ duration: Int) {
        insertDuration = duration
        if let selected { edit { $0.setDuration(selected.id, to: duration) } }
    }

    /// A sixteenth has no dotted form on the grid.
    var canDot: Bool {
        Self.value(of: duration).map { $0.dotted || $0.base > 1 } ?? false
    }

    func toggleDot() {
        guard canDot, let value = Self.value(of: duration) else { return }
        setDuration(value.dotted ? value.base : value.base * 3 / 2)
    }

    func tie() {
        guard let selected else { return }
        let end = selected.start + selected.duration
        let next = piece.notes.first { $0.pitch == selected.pitch && $0.hand == selected.hand && $0.start >= end }
        edit {
            if let next, next.start == end {
                $0.remove(next.id)
                $0.setDuration(selected.id, to: selected.duration + next.duration)
            } else {
                $0.setDuration(selected.id, to: min(2 * selected.duration, (next?.start ?? .max) - selected.start))
            }
        }
    }

    /// The sign the selected note is written with: 1 sharp, -1 flat, 0 none.
    var accidental: Int? {
        selected.map { Piece.spelling($0.pitch, fifths: piece.fifths, spelling: $0.spelling).alter }
    }

    /// The pitch of the selected note with another sign on the same line or space. Nil where that
    /// cannot be written: off the piano, or a sharp or flat that lands on a white key.
    private func pitch(withAccidental alter: Int) -> Int? {
        guard let selected, let accidental else { return nil }
        let pitch = selected.pitch - accidental + alter
        let black = [1, 3, 6, 8, 10].contains(pitch % 12)
        return Piece.pitchRange.contains(pitch) && (alter == 0 || black) ? pitch : nil
    }

    func canSetAccidental(_ alter: Int) -> Bool { pitch(withAccidental: alter) != nil }

    func setAccidental(_ alter: Int) {
        guard let selected, let pitch = pitch(withAccidental: alter) else { return }
        edit {
            $0.setPitch(selected.id, to: pitch)
            $0.setSpelling(selected.id, to: alter)
        }
        sound(pitch)
    }

    func setHand(_ hand: Hand) {
        guard let selected else { return }
        edit { $0.setHand(selected.id, to: hand) }
    }

    // MARK: Words

    var pitchName: String? {
        selected.map { Piece.pitchName($0.pitch, fifths: piece.fifths, spelling: $0.spelling) }
    }

    func beat(of note: PieceNote) -> String { NoteWords.beat(note, time: piece.time) }

    func bar(of note: PieceNote) -> Int { NoteWords.bar(note, time: piece.time) }

    /// "Quarter note · beat 2 · right hand", or with the bar first where the screen does not say it.
    func description(of note: PieceNote, withBar: Bool) -> String {
        let value = NoteWords.value(note.duration)
        return [
            withBar ? String(localized: "Bar \(bar(of: note))") : value.prefix(1).uppercased() + value.dropFirst(),
            String(localized: "beat \(beat(of: note))"), NoteWords.hand(note.hand),
        ]
        .joined(separator: " · ")
    }

    /// While dragging: "Up a minor third · snaps to G major", or where the note is moved to.
    var dragDescription: String? {
        guard let drag, let selected else { return nil }
        if drag.axis == .time { return String(localized: "To bar \(bar(of: selected)), beat \(beat(of: selected))") }
        let rule = drag.chromatic ? String(localized: "chromatic") : String(localized: "snaps to \(KeyName.major(piece.fifths))")
        let distance = selected.pitch - drag.pitch
        guard distance != 0 else { return rule.prefix(1).uppercased() + rule.dropFirst() }
        let interval = switch abs(distance) {
        case 1: String(localized: "a minor second")
        case 2: String(localized: "a major second")
        case 3: String(localized: "a minor third")
        case 4: String(localized: "a major third")
        case 5: String(localized: "a fourth")
        case 6: String(localized: "a tritone")
        case 7: String(localized: "a fifth")
        case 8: String(localized: "a minor sixth")
        case 9: String(localized: "a major sixth")
        case 10: String(localized: "a minor seventh")
        case 11: String(localized: "a major seventh")
        case 12: String(localized: "an octave")
        default: String(localized: "\(abs(distance)) semitones")
        }
        return "\(distance > 0 ? String(localized: "Up \(interval)") : String(localized: "Down \(interval)")) · \(rule)"
    }
}

/// The major scale of a key signature.
enum KeyScale {
    /// The pitch `steps` notes of the scale above (or below) `pitch`, kept on the piano. From a pitch
    /// outside the scale the first step goes to its neighbour in the scale.
    static func pitch(from pitch: Int, steps: Int, fifths: Int) -> Int {
        var pitch = pitch, left = abs(steps)
        let direction = steps.signum()
        while left > 0, Piece.pitchRange.contains(pitch + direction) {
            pitch += direction
            if Piece.isInKey(pitch, fifths: fifths) { left -= 1 }
        }
        return pitch
    }
}
