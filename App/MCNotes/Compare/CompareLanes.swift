import MCNotesCore
import SwiftUI

/// The sizes of the two lanes (design sections 06 and 10): a gutter, then bars side by side with the
/// bar label, the waveform and the piano roll under each other.
struct LaneFrame: Equatable {
    let regular: Bool
    /// The card.
    let size: CGSize
    /// The keys of the roll.
    let lowest: Int
    let highest: Int
    /// The size of the bar labels: 10 pt, more with large text.
    var labelSize: CGFloat = 10

    /// Bars in view: two in compact width, four in regular.
    static func across(regular: Bool) -> Int { regular ? 4 : 2 }

    var gutter: CGFloat { regular ? 40 : 28 }
    /// Grows with the bar labels.
    var header: CGFloat { (regular ? 30 : 28) + labelSize - 10 }
    var wave: CGFloat { regular ? 84 : 64 }
    /// 8 pt under the waveform, then the hairline.
    var rollTop: CGFloat { header + wave + 9 }
    var rollHeight: CGFloat { max(size.height - rollTop, 0) }
    var barWidth: CGFloat { max(size.width - gutter, 0) / CGFloat(Self.across(regular: regular)) }
    var row: CGFloat { rollHeight / CGFloat(highest - lowest + 1) }

    /// The top of a key's row, in the roll.
    func y(_ pitch: Int) -> CGFloat { CGFloat(highest - pitch) * row }
}

/// The recording and the transcription on one time axis: the waveform above, the piano roll below,
/// one cursor across both. The roll shows what was written (Fjord right hand, Fjord light left hand)
/// over what the model heard (grey), and offers what it heard and did not write.
struct CompareLanes: View {
    let content: CompareContent
    /// Bars to show: the piece, or the recording when it is longer.
    let bars: Int
    let regular: Bool
    /// The first bar in view.
    @Binding var firstBar: Int?
    let onAdd: (Candidate) -> Void

    /// The bar labels are interface text; the pitch labels belong to the roll and keep their size.
    @ScaledMetric(relativeTo: .caption2) private var labelSize: CGFloat = 10
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geometry in
            let frame = LaneFrame(
                regular: regular, size: geometry.size, lowest: content.lowest, highest: content.highest,
                labelSize: labelSize)
            if frame.barWidth > 0 {
                HStack(spacing: 0) {
                    gutter(frame)
                    ScrollView(.horizontal) {
                        LazyHStack(spacing: 0) {
                            ForEach(0..<bars, id: \.self) { bar in
                                CompareBar(bar: bar, content: content, frame: frame)
                                    .equatable()
                                    .frame(width: frame.barWidth, height: frame.size.height)
                            }
                        }
                        .scrollTargetLayout()
                        .overlay(alignment: .topLeading) {
                            let first = firstBar ?? 0
                            CandidateButtons(
                                content: content, visible: first..<first + LaneFrame.across(regular: regular), frame: frame,
                                onAdd: onAdd)
                        }
                        .overlay(alignment: .topLeading) {
                            CompareCursor(time: content.time, bars: bars, barWidth: frame.barWidth, onBar: follow)
                        }
                    }
                    .scrollIndicators(.hidden)
                    .scrollTargetBehavior(.viewAligned)
                    .scrollPosition(id: $firstBar, anchor: .leading)
                }
                .overlay(alignment: .top) {
                    Rectangle().fill(.ink.opacity(0.12)).frame(height: 0.5).offset(y: frame.rollTop - 1)
                }
            }
        }
        .clipShape(.rect(cornerRadius: Radius.card, style: .continuous))
    }

    /// The microphone beside the waveform, and the C of every octave beside the roll.
    private func gutter(_ frame: LaneFrame) -> some View {
        ZStack {
            Image(systemName: "mic")
                .font(.system(size: regular ? 15 : 13, weight: .medium))
                .foregroundStyle(.stone)
                .position(x: frame.gutter / 2, y: frame.header + frame.wave / 2)
            ForEach(Array(frame.lowest...frame.highest).filter { $0 % 12 == 0 }, id: \.self) { pitch in
                // Just above the line of its key.
                Text("C\(pitch / 12 - 1)")
                    .font(.system(size: regular ? 10 : 9, weight: .semibold))
                    .foregroundStyle(.stone)
                    .position(x: frame.gutter / 2, y: frame.rollTop + frame.y(pitch) - 4.5)
            }
        }
        .frame(width: frame.gutter, height: frame.size.height)
        .accessibilityHidden(true)
    }

    /// Keeps the bar of the cursor in view.
    private func follow(_ bar: Int) {
        let across = LaneFrame.across(regular: regular)
        let first = firstBar ?? 0
        guard !(first..<first + across).contains(bar) else { return }
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.35)) { firstBar = max(min(bar, bars - across), 0) }
    }
}

/// An Add button under each candidate of the bars in view, kept inside them. Where two would
/// overlap, the later one waits: a touch on its outline brings its button forward.
private struct CandidateButtons: View {
    let content: CompareContent
    /// The bars in view.
    let visible: Range<Int>
    let frame: LaneFrame
    let onAdd: (Candidate) -> Void

    /// The candidate whose Add button comes first where several would overlap.
    @State private var selected: Candidate.ID?
    /// The capsule as it is drawn: it grows with the text.
    @State private var pillSize = CGSize(width: 184, height: 34)

    private var unitsPerBar: Int { content.time.unitsPerBar }

    /// Where each candidate's outline is, and its button when there is room for it.
    private var items: [(candidate: Candidate, outline: CGPoint, pill: CGPoint?)] {
        let candidates = visible.flatMap { content.bar($0).candidates }
        // The whole capsule stays in view, as far as it fits.
        let leading = CGFloat(visible.lowerBound) * frame.barWidth + 6
        let trailing = CGFloat(visible.upperBound) * frame.barWidth - pillSize.width - 6
        var taken: [CGRect] = []
        return (candidates.filter { $0.id == selected } + candidates.filter { $0.id != selected }).map { candidate in
            let x = CGFloat(candidate.start) / CGFloat(unitsPerBar) * frame.barWidth
            let top = frame.rollTop + frame.y(candidate.pitch)
            let below = top + frame.row + 6
            // Above the outline where there is no room under it.
            let y = below + pillSize.height <= frame.size.height ? below : top - 6 - pillSize.height
            let pill = CGRect(origin: CGPoint(x: max(leading, min(x, trailing)), y: y), size: pillSize)
            let fits = !taken.contains { $0.insetBy(dx: -4, dy: -4).intersects(pill) }
            if fits { taken.append(pill) }
            return (candidate, CGPoint(x: x, y: top), fits ? pill.origin : nil)
        }
    }

    var body: some View {
        GlassEffectContainer {
            ZStack(alignment: .topLeading) {
                ForEach(items, id: \.candidate.id) { item in
                    let candidate = item.candidate
                    let pitch = NoteWords.spoken(Piece.pitchName(candidate.pitch, fifths: content.fifths, spelling: nil))
                    let name = String(localized: "\(pitch), bar \(candidate.start / unitsPerBar + 1)")
                    if let pill = item.pill {
                        Button {
                            onAdd(candidate)
                        } label: {
                            CandidateLabel()
                                .glassEffect(.regular.interactive(), in: .capsule)
                                // 34 pt in the lanes, 44 pt to touch.
                                .frame(minHeight: Size.touchTarget)
                                .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Add \(name)")
                        .accessibilityHint("Heard, not written")
                        .offset(x: pill.x, y: pill.y - max(0, Size.touchTarget - pillSize.height) / 2)
                    } else {
                        Button {
                            selected = candidate.id
                        } label: {
                            Color.clear.frame(width: Size.touchTarget, height: Size.touchTarget).contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Heard, not written: \(name)")
                        .offset(x: item.outline.x, y: item.outline.y + frame.row / 2 - Size.touchTarget / 2)
                    }
                }
            }
        }
        .background(alignment: .topLeading) {
            CandidateLabel().hidden().onGeometryChange(for: CGSize.self) { $0.size } action: { pillSize = $0 }
        }
    }
}

/// "Heard, not written" and Add: what is on the glass capsule. The whole capsule adds the note.
private struct CandidateLabel: View {
    @ScaledMetric(relativeTo: .caption) private var textSize: CGFloat = 12

    var body: some View {
        HStack(spacing: Spacing.s8) {
            Text("Heard, not written").font(.system(size: textSize, weight: .medium)).foregroundStyle(.ink)
            Text("Add")
                .font(.system(size: textSize, weight: .semibold))
                .foregroundStyle(.fjord)
                .padding(.horizontal, 10)
                .frame(minHeight: 24)
                .background(.fjordWash, in: .capsule)
        }
        .lineLimit(1)
        .fixedSize()
        .padding(.leading, Spacing.s12)
        .padding(.trailing, 6)
        .frame(minHeight: 34)
    }
}

/// The cursor: a 1.5 pt Fjord line across both lanes. Only this view follows the playback clock.
private struct CompareCursor: View {
    let time: TimeSignature
    let bars: Int
    let barWidth: CGFloat
    /// The cursor came into another bar.
    let onBar: (Int) -> Void

    @Environment(PlaybackEngine.self) private var engine
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let unit = time.cursorUnit(engine.positionUnits, reduceMotion: reduceMotion)
        let position = unit / Double(time.unitsPerBar)
        Rectangle()
            .fill(.fjord)
            .frame(width: 1.5)
            .offset(x: max(CGFloat(position) * barWidth - 0.75, 0))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onChange(of: min(Int(position), bars - 1)) { _, bar in onBar(bar) }
    }
}

/// One bar of both lanes. Notes and regions that cross a barline are drawn by both bars, each its part.
/// Drawn again only when the content or the sizes change, not when the balance, the speed or the loop does.
private struct CompareBar: View, Equatable {
    let bar: Int
    let content: CompareContent
    let frame: LaneFrame

    nonisolated static func == (a: CompareBar, b: CompareBar) -> Bool {
        a.bar == b.bar && a.content.id == b.content.id && a.frame == b.frame
    }

    private var unitsPerBar: Double { Double(content.time.unitsPerBar) }
    /// Grid units in this bar.
    private var units: Range<Double> { Double(bar) * unitsPerBar..<Double(bar + 1) * unitsPerBar }

    var body: some View {
        let inBar = content.bar(bar)
        VStack(alignment: .leading, spacing: 0) {
            Text("Bar \(bar + 1)")
                .font(.system(size: frame.labelSize, weight: .semibold))
                .tracking(0.09 * frame.labelSize)
                .textCase(.uppercase)
                .monospacedDigit()
                .foregroundStyle(.stone)
                .lineLimit(1)
                .padding(.leading, Spacing.s12)
                .frame(height: frame.header)
            Canvas { context, size in drawWave(&context, size) }
                .frame(height: frame.wave)
            Canvas { context, size in drawRoll(&context, size, inBar) }
                .frame(height: frame.rollHeight)
                .padding(.top, 9)
        }
        // The notes are read on the score; here a bar says how much was written and what was left out.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.spoken(bar: bar, inBar))
    }

    /// "Bar 2, 9 notes written, 1 heard and not written"
    private static func spoken(bar: Int, _ inBar: CompareContent.Bar) -> String {
        let written = String(localized: "\(inBar.written) notes written")
        let heard = inBar.candidates.isEmpty ? "" : String(localized: ", \(inBar.candidates.count) heard and not written")
        return "\(String(localized: "Bar \(bar + 1)")), \(written)\(heard)"
    }

    /// Where a grid unit is, across this bar.
    private func x(_ unit: Double) -> CGFloat {
        CGFloat((unit - units.lowerBound) / unitsPerBar) * frame.barWidth
    }

    /// Rounded Stone bars, 1.5 pt wide and 3 pt apart, on a grid that runs through all bars.
    private func drawWave(_ context: inout GraphicsContext, _ size: CGSize) {
        guard content.levelsPerSecond > 0 else { return }
        let levels = content.levels
        let step: CGFloat = 3, width: CGFloat = 1.5
        let left = CGFloat(bar) * frame.barWidth
        let seconds = unitsPerBar / content.unitsPerSecond / Double(frame.barWidth)  // per point
        for index in Int((left / step).rounded(.down))..<Int(((left + size.width) / step).rounded(.up)) {
            let time = Double(CGFloat(index) * step) * seconds + content.offset
            let from = Int(time * content.levelsPerSecond)
            let to = min(max(from + 1, Int((time + Double(step) * seconds) * content.levelsPerSecond)), levels.count)
            guard time >= 0, from < to else { continue }
            let height = max(2, CGFloat(levels[from..<to].max() ?? 0) * (size.height - 4))
            let rect = CGRect(
                x: CGFloat(index) * step - left + (step - width) / 2, y: (size.height - height) / 2, width: width,
                height: height)
            context.fill(Path(roundedRect: rect, cornerRadius: width / 2), with: .color(.stone))
        }
    }

    private func drawRoll(_ context: inout GraphicsContext, _ size: CGSize, _ inBar: CompareContent.Bar) {
        let row = frame.row
        let beats = content.time.beats
        // The rows of the black keys, and a line under every C.
        for pitch in frame.lowest...frame.highest {
            if [1, 3, 6, 8, 10].contains(pitch % 12) {
                context.fill(Path(CGRect(x: 0, y: frame.y(pitch), width: size.width, height: row)), with: .color(.rollBlackKey))
            } else if pitch % 12 == 0 {
                let y = frame.y(pitch) + row
                context.stroke(Path { $0.move(to: CGPoint(x: 0, y: y)); $0.addLine(to: CGPoint(x: size.width, y: y)) }, with: .color(.mist), lineWidth: 1)
            }
        }
        // Beats, and the barlines stronger. A barline is half in each bar.
        for beat in 0...beats {
            let x = size.width * CGFloat(beat) / CGFloat(beats)
            context.stroke(
                Path { $0.move(to: CGPoint(x: x, y: 0)); $0.addLine(to: CGPoint(x: x, y: size.height)) },
                with: .color(beat == 0 || beat == beats ? .rollBarline : .rollBeat), lineWidth: 1)
        }
        // What the model heard: stronger where it was surer.
        context.drawLayer { layer in
            layer.addFilter(.blur(radius: 2.6))
            for region in inBar.regions {
                let from = region.start * content.unitsPerSecond, to = region.end * content.unitsPerSecond
                let rect = CGRect(x: x(from) - 1, y: frame.y(region.pitch) - 1, width: x(to) - x(from) + 2, height: row + 2)
                layer.fill(
                    Path(roundedRect: rect, cornerRadius: 3),
                    with: .color(.rollHeard.opacity(0.14 + 0.3 * Double(region.strength))))
            }
        }
        // What was written.
        for note in inBar.notes {
            let left = x(Double(note.start))
            let rect = CGRect(
                x: left + 0.75, y: frame.y(note.pitch) + 0.75,
                width: max(3, x(Double(note.start + note.duration)) - left - 1.5), height: max(row - 1.5, 1))
            context.fill(Path(roundedRect: rect, cornerRadius: 2), with: .color(note.hand == .right ? .fjord : .fjordLight))
        }
        // Heard, not written.
        for candidate in inBar.outlines {
            let left = x(Double(candidate.start))
            let rect = CGRect(
                x: left - 2, y: frame.y(candidate.pitch) - 2.5,
                width: x(Double(candidate.start + candidate.duration)) - left + 4, height: row + 5)
            context.stroke(
                Path(roundedRect: rect, cornerRadius: 4), with: .color(.fjord),
                style: StrokeStyle(lineWidth: 1.25, dash: [3, 2.5]))
        }
    }
}

/// The greys of the roll in the mockup, between Paper and Mist.
private extension Color {
    static let rollBlackKey = Color(.sRGB, red: 0xF3 / 255.0, green: 0xF5 / 255.0, blue: 0xF2 / 255.0)
    static let rollBeat = Color(.sRGB, red: 0xEC / 255.0, green: 0xEF / 255.0, blue: 0xEC / 255.0)
    static let rollBarline = Color(.sRGB, red: 0xD3 / 255.0, green: 0xD8 / 255.0, blue: 0xD4 / 255.0)
    static let rollHeard = Color(.sRGB, red: 0x6F / 255.0, green: 0x7B / 255.0, blue: 0x84 / 255.0)
}

#if DEBUG
#Preview("Lanes with what was heard") {
    @Previewable @State var firstBar: Int? = 0
    @Previewable @State var piece = Piece.preview
    let unitsPerSecond = piece.unitsPerSecond
    // Every written note was heard, a little longer than written, and a G4 in bar 2 that was not written.
    let regions =
        Piece.preview.notes.map {
            HeardRegion(
                pitch: $0.pitch, start: Double($0.start) / unitsPerSecond,
                end: (Double($0.start) + Double($0.duration) * 1.2) / unitsPerSecond, strength: Float($0.pitch % 5) / 8 + 0.3,
                isNote: true)
        } + [HeardRegion(pitch: 67, start: 20 / unitsPerSecond, end: 23 / unitsPerSecond, strength: 0.9, isNote: true)]
    let levels: [Float] = (0..<700).map { Float(0.15 + 0.85 * abs(sin(Double($0) * 0.31) * sin(Double($0) * 0.083 + 1))) }
    return Card {
        CompareLanes(
            content: CompareContent(piece: piece, heard: HeardAudio(regions: regions, levels: levels, levelsPerSecond: 50)),
            bars: piece.barCount, regular: false, firstBar: $firstBar
        ) { piece.add(pitch: $0.pitch, start: $0.start, duration: $0.duration, hand: .right) }
    }
    .frame(height: 496)
    .padding(Spacing.cardMargin)
    .frame(maxHeight: .infinity)
    .background(.snow)
    .environment(PlaybackEngine())
}
#endif
