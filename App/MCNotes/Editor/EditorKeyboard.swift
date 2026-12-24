import MCNotesCore
import SwiftUI

/// The piano under the score: all 88 keys in a horizontal scroll view, drawn in a `Canvas`. The key of
/// the selected note is Fjord; while a note is dragged, the pitch it came from is marked with a dashed
/// outline. Above the keys, in compact width, a strip shows which part of the piano is in view.
///
/// A tap on a key goes to `EditorModel.keyTapped`.
struct EditorKeyboard: View {
    let model: EditorModel
    /// White keys across the width: 15 (C4 to C6) in compact width, 36 (five octaves) in regular.
    var whiteKeysInView = 15
    var keysHeight: CGFloat = 184
    /// From the bottom edge to the baseline of the octave names.
    var labelInset: CGFloat = 30
    var showsRange = true
    /// The pitch at the leading edge to begin with.
    var firstPitch = 60

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var position = ScrollPosition(edge: .leading)
    @State private var offset: CGFloat = 0
    @State private var width: CGFloat = 0

    private static let whites = Array(Piece.pitchRange).filter { !isBlack($0) }
    private static let rangeHeight: CGFloat = 32

    private static func isBlack(_ pitch: Int) -> Bool {
        [1, 3, 6, 8, 10].contains(pitch % 12)
    }

    /// Never narrower than a fingertip can tell apart, in a narrow window.
    private var keyWidth: CGFloat { max(width / CGFloat(whiteKeysInView), 22) }

    /// The x of the left edge of a pitch's white key (for a black key: of the white key below it).
    private func x(of pitch: Int) -> CGFloat {
        CGFloat(Self.whites.firstIndex { $0 >= (Self.isBlack(pitch) ? pitch - 1 : pitch) } ?? 0) * keyWidth
    }

    var body: some View {
        let active = model.selected?.pitch
        let previous = model.drag.flatMap { $0.pitch == active ? nil : $0.pitch }
        VStack(spacing: 0) {
            if showsRange { range }
            ScrollView(.horizontal) {
                Canvas { context, size in
                    draw(in: &context, height: size.height, active: active, previous: previous)
                }
                .frame(width: keyWidth * CGFloat(Self.whites.count), height: keysHeight)
                .contentShape(.rect)
                .gesture(SpatialTapGesture().onEnded { model.keyTapped(pitch(at: $0.location)) })
            }
            .scrollIndicators(.hidden)
            .scrollPosition($position)
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.x } action: { offset = $1 }
        }
        .background(Color.fog.ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) { EditorHairline() }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        // Once the keys have their width: the selected note in the middle, or else the first pitch at the edge.
        .task(id: width) {
            guard width > 0 else { return }
            position.scrollTo(x: active.map { x(of: $0) + keyWidth / 2 - width / 2 } ?? x(of: firstPitch))
        }
        // The key of the selected note comes into view.
        .onChange(of: active) {
            guard let active, width > 0 else { return }
            let x = x(of: active)
            if x < offset || x + keyWidth > offset + width {
                withAnimation(reduceMotion ? nil : .snappy) { position.scrollTo(x: x + keyWidth / 2 - width / 2) }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Piano keyboard")
        .accessibilityValue(model.pitchName ?? "")
        .accessibilityAdjustableAction { model.nudge($0 == .increment ? 1 : -1) }
    }

    /// "C4 – C6" and the strip: Mist for the whole piano, Slate for the part in view.
    private var range: some View {
        let count = Self.whites.count
        let first = width > 0 ? min(max(Int((offset / keyWidth).rounded()), 0), count - 1) : 0
        let last = min(first + max(Int((width / keyWidth).rounded()), 1) - 1, count - 1)
        func name(_ index: Int) -> String { Piece.pitchName(Self.whites[index], fifths: 0, spelling: nil) }
        return HStack {
            Eyebrow(verbatim: "\(name(first)) – \(name(last))").monospacedDigit()
            Spacer()
            Capsule().fill(.mist).frame(width: 120, height: 4)
                .overlay(alignment: .leading) {
                    Capsule().fill(.slate)
                        .frame(width: 120 * CGFloat(last - first + 1) / CGFloat(count))
                        .offset(x: 120 * CGFloat(first) / CGFloat(count))
                }
        }
        .padding(.horizontal, Spacing.textMargin)
        .frame(height: Self.rangeHeight)
        .accessibilityHidden(true)
    }

    private func pitch(at point: CGPoint) -> Int {
        let whites = Self.whites
        let index = min(max(Int(point.x / keyWidth), 0), whites.count - 1)
        if point.y < keysHeight * 0.6 {
            // The black keys sit on the edges of this white key.
            for (edge, below) in [(index + 1, index), (index, index - 1)] where below >= 0 {
                let black = whites[below] + 1
                if Self.isBlack(black), black <= Piece.pitchRange.upperBound, abs(point.x - CGFloat(edge) * keyWidth) <= keyWidth * 0.3 {
                    return black
                }
            }
        }
        return whites[index]
    }

    private func draw(in context: inout GraphicsContext, height: CGFloat, active: Int?, previous: Int?) {
        let keyWidth = keyWidth
        guard keyWidth > 0 else { return }
        // The keys start above the top edge, so that only their lower corners are round.
        for (index, pitch) in Self.whites.enumerated() {
            let x = CGFloat(index) * keyWidth, on = pitch == active
            let key = Path(roundedRect: CGRect(x: x + 0.5, y: -8, width: max(0, keyWidth - 1), height: height + 7.5), cornerRadius: 5)
            context.fill(key, with: .color(on ? .fjord : .paper))
            context.stroke(key, with: .color(on ? .fjord : .mist), lineWidth: 1)
            if pitch == previous {
                let ring = Path(ellipseIn: CGRect(x: x + keyWidth / 2 - 5, y: height - 39, width: 10, height: 10))
                context.stroke(ring, with: .color(.fjord), style: StrokeStyle(lineWidth: 1, dash: [2, 2]))
            }
            if pitch % 12 == 0 {
                context.draw(
                    Text("C\(pitch / 12 - 1)").font(.system(size: keyWidth < 16 ? 8 : 10, weight: .medium))
                        .foregroundStyle(on ? Color.white : Color.stone),
                    at: CGPoint(x: x + keyWidth / 2, y: height - labelInset), anchor: .bottom)
            } else if on {
                context.fill(
                    Path(ellipseIn: CGRect(x: x + keyWidth / 2 - 3, y: height - labelInset - 7, width: 6, height: 6)), with: .color(.white))
            }
        }
        for (index, white) in Self.whites.enumerated() {
            let pitch = white + 1
            guard Self.isBlack(pitch), pitch <= Piece.pitchRange.upperBound else { continue }
            let keyHeight = height * 0.6, blackWidth = keyWidth * 0.6
            let rect = CGRect(x: CGFloat(index + 1) * keyWidth - blackWidth / 2, y: -8, width: blackWidth, height: keyHeight + 8)
            let key = Path(roundedRect: rect, cornerRadius: 3.5)
            context.fill(key, with: .color(pitch == active ? .fjord : .ink))
            if pitch == previous {
                context.stroke(key, with: .color(.fjordLight), style: StrokeStyle(lineWidth: 2, dash: [3, 2]))
            }
            if pitch == active {
                context.fill(Path(ellipseIn: CGRect(x: rect.midX - 2.6, y: keyHeight - 12.6, width: 5.2, height: 5.2)), with: .color(.white))
            }
        }
    }
}
