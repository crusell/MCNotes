import MCNotesCore
import SwiftUI

/// Keeps the last layout, so that a view that is drawn again for another reason (the cursor moving)
/// does not lay the piece out again.
@MainActor
final class EditorLayoutCache {
    private var key: (piece: Piece, width: Double, bars: Range<Int>?)?
    private var layout: ScoreLayout?

    func layout(_ piece: Piece, width: Double, barsPerSystem: Int, style: ScoreStyle, bars: Range<Int>? = nil) -> ScoreLayout {
        if let layout, let key, key.width == width, key.bars == bars, key.piece == piece { return layout }
        let made = ScoreLayout(piece: piece, width: width, barsPerSystem: barsPerSystem, style: style, barRange: bars)
        key = (piece, width, bars)
        layout = made
        return made
    }
}

/// One system of the score with the editor's touches on it.
///
/// A tap selects the nearest notehead (in Erase mode it removes the note; in Add mode a tap on the
/// staff places a note). A drag that starts on a notehead moves the note: up and down in pitch by
/// steps of the key, or by semitones after a long press; sideways in time by the grid. Touches
/// elsewhere are left to the scroll view around the system.
struct EditorSystemView: View {
    let model: EditorModel
    let layout: ScoreLayout
    let system: Int

    @State private var touch: Touch?
    /// True while the drag gesture has a touch. It is false again when the gesture ends, and also when
    /// it is cancelled (the scroll view took the touch, an alert, the app left), which `onEnded` never hears of.
    @GestureState private var touching = false
    /// Counts the long presses, for the haptic.
    @State private var holds = 0

    /// How far from a notehead a touch still means that note, in staff spaces. In Add mode only the
    /// head itself, so that a tap beside a note (a chord tone, the next sixteenth) adds one.
    private var reach: Double { model.mode == .add ? 0.75 : 2 }

    private struct Touch {
        var note: PieceNote.ID?
        /// The grid units of this system and their x, as they were when the touch began.
        var stops: [(unit: Int, x: Double)] = []
        var startX = 0.0
        var dragging = false
        var chromatic = false
        var hold: Task<Void, Never>?
    }

    var body: some View {
        let notes = layout.notes(inSystem: system)
        EditorSystemScore(model: model, layout: layout, system: system)
            .accessibilityHidden(true)
            .contentShape(.rect)
            .gesture(SpatialTapGesture().onEnded { tap($0.location) })
            .overlay {
                // Only the noteheads take drags, so that the rest of the score still scrolls.
                Color.clear.contentShape(noteheads(of: notes)).gesture(noteDrag)
            }
            .overlay { noteElements(notes) }
            .sensoryFeedback(.impact, trigger: holds)
            .onChange(of: touching) {
                // What a cancelled gesture left behind: the next touch starts anew.
                if !touching, let stale = touch {
                    stale.hold?.cancel()
                    touch = nil
                    model.endDrag()
                }
            }
    }

    /// The area around the noteheads where `layout.hit` finds a note.
    private func noteheads(of notes: [PieceNote]) -> Path {
        let reach = reach * layout.style.staffSpace
        var path = Path()
        for note in notes {
            guard let rect = layout.frame(of: note.id)?.rect else { continue }
            path.addEllipse(in: CGRect(x: rect.midX - reach, y: rect.midY - reach, width: 2 * reach, height: 2 * reach))
        }
        return path
    }

    /// The notes for VoiceOver: "E5, quarter note, bar 2, beat 2, right hand". Activating one selects it.
    private func noteElements(_ notes: [PieceNote]) -> some View {
        ZStack {
            ForEach(notes) { note in
                if let rect = layout.frame(of: note.id)?.rect {
                    Color.clear
                        .frame(width: max(rect.width, 24), height: max(rect.height, 24))
                        .position(x: rect.midX, y: rect.midY)
                        .accessibilityElement()
                        .accessibilityLabel(NoteWords.spoken(note, fifths: layout.fifths, time: layout.time))
                        .accessibilityAddTraits(note.id == model.selection ? [.isButton, .isSelected] : .isButton)
                        .accessibilityAction {
                            if model.mode == .erase { model.remove(note.id) } else { model.select(note.id) }
                        }
                }
            }
        }
        .allowsHitTesting(false)
    }

    private func tap(_ point: CGPoint) {
        switch layout.hit(point, inSystem: system, reach: reach) {
        case .note(let id):
            if model.mode == .erase { model.remove(id) } else { model.select(id) }
        case .staff(let unit, let pitch, let hand):
            if model.mode == .add { model.add(pitch: pitch, unit: unit, hand: hand) } else { model.selection = nil }
        case nil:
            break
        }
    }

    private var noteDrag: some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($touching) { _, touching, _ in touching = true }
            .onChanged { value in
                if touch == nil { begin(at: value.startLocation) }
                move(by: value.translation)
            }
            .onEnded { value in
                let ended = touch
                touch = nil
                ended?.hold?.cancel()
                if ended?.dragging == true {
                    model.endDrag()
                } else if ended?.note == nil || model.mode == .erase {
                    // A touch that moved is a swipe or a scroll, not a tap.
                    if hypot(value.translation.width, value.translation.height) <= Self.slop { tap(value.startLocation) }
                }
            }
    }

    /// How far a touch moves before it is a drag.
    private static let slop: CGFloat = 8

    private func begin(at point: CGPoint) {
        guard case .note(let id) = layout.hit(point, inSystem: system, reach: reach), model.mode != .erase else {
            touch = Touch()
            return
        }
        model.select(id)
        guard let note = model.selected, let start = layout.position(ofUnit: Double(note.start)), start.system == system else {
            touch = Touch(note: id)
            return
        }
        let bars = layout.systems[system].bars
        let units = bars.lowerBound * model.piece.unitsPerBar..<bars.upperBound * model.piece.unitsPerBar
        let stops = units.compactMap { unit in layout.position(ofUnit: Double(unit)).map { (unit, $0.x) } }
        // Holding still for a moment before dragging: the drag is chromatic.
        let hold = Task {
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled, touch?.dragging == false else { return }
            touch?.chromatic = true
            holds += 1
        }
        touch = Touch(note: id, stops: stops, startX: start.x, hold: hold)
    }

    private func move(by translation: CGSize) {
        guard var current = touch, let id = current.note else { return }
        if !current.dragging {
            guard hypot(translation.width, translation.height) > Self.slop else { return }
            current.hold?.cancel()
            current.dragging = true
            touch = current
            model.beginDrag(
                id, axis: abs(translation.height) >= abs(translation.width) ? .pitch : .time, chromatic: current.chromatic)
        }
        switch model.drag?.axis {
        case .pitch:
            model.dragPitch(steps: Int((-translation.height / (layout.style.staffSpace / 2)).rounded()))
        case .time:
            let x = current.startX + translation.width
            if let nearest = current.stops.min(by: { abs($0.x - x) < abs($1.x - x) }) { model.dragTime(toUnit: nearest.unit) }
        case nil:
            break
        }
    }
}

/// The drawn system with the playback cursor. Only this view follows the playback clock, so the
/// gestures and the VoiceOver elements around it are not made again at every tick.
private struct EditorSystemScore: View {
    let model: EditorModel
    let layout: ScoreLayout
    let system: Int

    @Environment(PlaybackEngine.self) private var engine
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let position = engine.isPlaying ? engine.positionUnits : nil
        ScoreSystemView(
            layout: layout, system: system,
            cursorUnit: position.map { layout.time.cursorUnit($0, reduceMotion: reduceMotion) },
            selection: model.selection,
            sounding: position.map { layout.notes(inSystem: system).sounding(at: $0) } ?? [],
            ghost: model.drag.map { (pitch: $0.pitch, unit: $0.start) })
    }
}

/// Turns the page of the compact score with the playback. Only this view follows the playback clock.
private struct PageFollower: View {
    let model: EditorModel
    @Environment(PlaybackEngine.self) private var engine

    var body: some View {
        Color.clear
            .onChange(of: engine.isPlaying ? Int(engine.positionUnits) / model.piece.unitsPerBar : nil) { _, playing in
                if let playing, playing < model.piece.barCount, playing != model.page { model.page = playing }
            }
    }
}

/// Compact width: the score at the larger editing size, one bar to a page with the next bar showing
/// at the trailing edge, under a header that says which bar it is.
struct EditorPagedScore: View {
    let model: EditorModel
    @State private var width: CGFloat = 393

    /// The header and the room for one system in the mockup.
    private static let headerHeight: CGFloat = 50
    private static let minHeight: CGFloat = 300

    var body: some View {
        @Bindable var model = model
        let bars = model.piece.barCount
        let page = min(model.page ?? 0, bars - 1)
        ZStack(alignment: .top) {
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 0) {
                    ForEach(0..<bars, id: \.self) { bar in
                        EditorPage(model: model, bar: bar, width: width)
                            .frame(width: width, alignment: .topLeading)
                            .clipped()
                            .contentShape(.rect)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: $model.page)
            .scrollIndicators(.hidden)
            .padding(.top, Self.headerHeight)

            HStack {
                Eyebrow("Bar \(page + 1) of \(bars)").monospacedDigit()
                Spacer()
                // One mark for each bar, while they fit.
                if bars <= 12 {
                    HStack(spacing: 3) {
                        ForEach(0..<bars, id: \.self) { bar in
                            Capsule().fill(bar == page ? Color.fjord : Color.mist).frame(width: 18, height: 4)
                        }
                    }
                    .accessibilityHidden(true)
                }
            }
            .padding(.top, 14)
            .padding(.horizontal, Spacing.textMargin)
            .accessibilityElement(children: .combine)
            .accessibilityAdjustableAction { direction in
                let next = page + (direction == .increment ? 1 : -1)
                if (0..<bars).contains(next) { model.page = next }
            }
        }
        .frame(maxWidth: .infinity, minHeight: Self.minHeight, alignment: .top)
        .background(.paper)
        .background { PageFollower(model: model) }
        .overlay(alignment: .top) { EditorHairline(opacity: 0.1) }
        .overlay(alignment: .bottom) { EditorHairline(opacity: 0.1) }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }
}

/// One page of the paged score: its bar and the next one, laid out as a system of two bars.
private struct EditorPage: View {
    let model: EditorModel
    let bar: Int
    let width: CGFloat
    @State private var cache = EditorLayoutCache()

    var body: some View {
        // As in the mockup: a system 540 pt wide on a 393 pt screen, 14 pt in from the edge.
        let layout = cache.layout(
            model.piece, width: Double(width) * 540 / 393, barsPerSystem: 2,
            style: ScoreStyle(staffSpace: StaffSpace.editingCompact), bars: bar..<bar + 2)
        EditorSystemView(model: model, layout: layout, system: 0)
            .padding(.leading, 14)
    }
}

/// Regular width: the whole score under its title, four bars to a system.
struct EditorFullScore: View {
    let model: EditorModel
    @State private var cache = EditorLayoutCache()
    @State private var width: CGFloat = 0
    @ScaledMetric(relativeTo: .title) private var titleSize: CGFloat = 28

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                Text(model.piece.title)
                    .font(.system(size: titleSize, weight: .semibold, design: .serif))
                    .tracking(-0.01 * titleSize)
                    .foregroundStyle(.ink)
                    .multilineTextAlignment(.center)
                    .frame(minHeight: titleSize * 34 / 28)
                    .padding(.top, Spacing.s16)
                    .padding(.bottom, 10)
                    .padding(.horizontal, Spacing.regularChromeMargin)
                    .accessibilityAddTraits(.isHeader)
                let scoreWidth = width - 2 * Spacing.regularScoreMargin.lowerBound
                if scoreWidth > 200 {
                    let layout = cache.layout(
                        model.piece, width: Double(scoreWidth), barsPerSystem: scoreWidth >= 560 ? 4 : 2,
                        style: ScoreStyle(staffSpace: StaffSpace.editingRegular, showBarNumbers: true, showTempo: true))
                    ForEach(layout.systems.indices, id: \.self) { index in
                        EditorSystemView(model: model, layout: layout, system: index)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.bottom, Spacing.s24)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }
}

/// The line at the edge of a band or a column: Ink at 12 %, or at 10 % around the paper band of the score.
struct EditorHairline: View {
    var vertical = false
    var opacity = 0.12

    var body: some View {
        Rectangle().fill(.ink.opacity(opacity))
            .frame(width: vertical ? 0.5 : nil, height: vertical ? nil : 0.5)
    }
}
