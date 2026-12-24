import MCNotesCore
import SwiftUI

/// One half of the tempo stepper: a 44 x 36 Fog capsule with a minus or a plus. Repeats while held.
struct StepButton: View {
    let systemImage: String
    let label: String
    let action: () -> Void
    @ScaledMetric(relativeTo: .body) private var glyphSize: CGFloat = 22

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: glyphSize, weight: .regular))
                .foregroundStyle(.ink)
                .frame(width: 44, height: 36)
                .background(.fog, in: .capsule)
                // Takes touches over 44 pt without growing the row.
                .padding(.vertical, 4)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .buttonRepeatBehavior(.enabled)
        .padding(.vertical, -4)
        .accessibilityLabel(label)
    }
}

extension Piece {
    /// A whole number of beats per minute that a piece can have.
    static func clampedBPM(_ bpm: Double) -> Double {
        min(max(bpm.rounded(), bpmRange.lowerBound), bpmRange.upperBound)
    }
}

/// The tempo between a minus and a plus button.
struct TempoStepper: View {
    @Binding var bpm: Double
    /// The large number with "BPM" under it, as on the recording screen; otherwise the number of a settings row.
    var large = false
    @ScaledMetric(relativeTo: .title) private var numberSize: CGFloat = 28
    @ScaledMetric(relativeTo: .caption2) private var captionSize: CGFloat = 10

    var body: some View {
        HStack(spacing: Spacing.s12) {
            StepButton(systemImage: "minus", label: "Slower") { bpm = Piece.clampedBPM(bpm.rounded() - 1) }
            Group {
                if large {
                    VStack(spacing: 0) {
                        Text("\(Int(bpm.rounded()))")
                            .font(.system(size: numberSize, weight: .semibold).monospacedDigit())
                            .tracking(-0.02 * numberSize)
                            .foregroundStyle(.ink)
                            .frame(minWidth: 48, minHeight: 30)
                        Text("BPM")
                            .font(.system(size: captionSize, weight: .semibold))
                            .tracking(0.09 * captionSize)
                            .foregroundStyle(.stone)
                    }
                } else {
                    Text("\(Int(bpm.rounded()))")
                        .textStyle(.headline)
                        .monospacedDigit()
                        .foregroundStyle(.ink)
                        .frame(minWidth: 38)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(Int(bpm.rounded())) beats per minute")
            StepButton(systemImage: "plus", label: "Faster") { bpm = Piece.clampedBPM(bpm.rounded() + 1) }
        }
    }
}

/// The segmented control of the design: a Fog track with radius 12, segments 30 pt high (touches
/// over 44), the chosen one white with a hairline. Segments share the width they are given.
struct SegmentedControl<Value: Hashable>: View {
    struct Segment {
        let value: Value
        let title: String
        /// What VoiceOver says, when the title is a symbol.
        var name: String?
    }

    let label: String
    @Binding var selection: Value
    let segments: [Segment]
    @ScaledMetric(relativeTo: .subheadline) private var textSize: CGFloat = 14

    var body: some View {
        HStack(spacing: 0) {
            ForEach(segments, id: \.value) { segment in
                let chosen = segment.value == selection
                Button {
                    selection = segment.value
                } label: {
                    Text(segment.title)
                        .font(.system(size: textSize, weight: chosen ? .semibold : .medium))
                        .foregroundStyle(chosen ? .ink : .slate)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, minHeight: 30)
                        .background {
                            if chosen {
                                RoundedRectangle(cornerRadius: 9, style: .continuous).fill(.white)
                                    .overlay { RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(.hairline, lineWidth: 0.5) }
                            }
                        }
                        .padding(.vertical, 7)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(segment.name ?? segment.title)
                .accessibilityAddTraits(chosen ? .isSelected : [])
            }
        }
        .padding(.vertical, -7)
        .padding(3)
        .background(.fog, in: .rect(cornerRadius: Radius.segmented, style: .continuous))
        .sensoryFeedback(.selection, trigger: selection)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }
}

/// A row of a settings group: title, an optional line under it, and a control at the trailing edge.
struct SettingsRow<Control: View>: View {
    let title: String
    var detail: String?
    var minHeight: CGFloat = 56
    @ViewBuilder let control: Control

    var body: some View {
        HStack(spacing: Spacing.s12) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).textStyle(.body).foregroundStyle(.ink)
                if let detail {
                    Text(detail).textStyle(.footnote).foregroundStyle(.stone)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            control
        }
        .padding(.horizontal, Spacing.s16)
        .padding(.vertical, 10)
        .frame(minHeight: minHeight)
    }
}

/// The hairline between two rows of a group.
struct RowSeparator: View {
    var body: some View {
        Rectangle().fill(.ink.opacity(0.1)).frame(height: 0.5)
    }
}

extension TimeSignature {
    /// The metres the transcription can write.
    static let choices = [
        TimeSignature(beats: 2, beatUnit: 4), TimeSignature(beats: 3, beatUnit: 4),
        TimeSignature(beats: 4, beatUnit: 4), TimeSignature(beats: 6, beatUnit: 8),
    ]

    /// "4/4"
    var name: String { "\(beats)/\(beatUnit)" }
}

enum KeyName {
    /// Key signatures in the order of the menu: C, then sharps, then flats.
    static let choices = [0, 1, 2, 3, 4, 5, 6, 7, -1, -2, -3, -4, -5, -6, -7]

    /// "G major" for one sharp.
    static func major(_ fifths: Int) -> String {
        let tonics = ["C♭", "G♭", "D♭", "A♭", "E♭", "B♭", "F", "C", "G", "D", "A", "E", "B", "F♯", "C♯"]
        return tonics[min(max(fifths, -7), 7) + 7] + " major"
    }
}

/// The hand split on a small keyboard (C3 to E5): keys left of the marker belong to the left hand.
/// Drag anywhere on it to move the marker between white keys.
struct SplitKeyboard: View {
    @Binding var split: Int

    private static let whites = (48...76).filter { !isBlack($0) }

    private static func isBlack(_ pitch: Int) -> Bool {
        [1, 3, 6, 8, 10].contains(pitch % 12)
    }

    /// Where the marker stands: the number of white keys to its left.
    private var position: Int {
        Self.whites.firstIndex { $0 >= split } ?? Self.whites.count - 1
    }

    static func name(_ pitch: Int) -> String {
        Piece.pitchName(pitch, fifths: 0, spelling: nil)
    }

    var body: some View {
        GeometryReader { geometry in
            Canvas { context, size in
                let keyWidth = size.width / CGFloat(Self.whites.count)
                let height = size.height
                // The keys start above the top edge, so that only their lower corners are round.
                for (index, pitch) in Self.whites.enumerated() {
                    let key = Path(
                        roundedRect: CGRect(x: CGFloat(index) * keyWidth + 0.5, y: -8, width: max(0, keyWidth - 1), height: height + 7.5),
                        cornerRadius: 5)
                    context.fill(key, with: .color(pitch < split ? .fjordWash : .paper))
                    context.stroke(key, with: .color(.mist), lineWidth: 1)
                }
                for (index, pitch) in Self.whites.enumerated() where Self.isBlack(pitch + 1) && pitch + 1 <= 76 {
                    let width = keyWidth * 0.6
                    let key = CGRect(x: CGFloat(index + 1) * keyWidth - width / 2, y: -8, width: width, height: height * 0.6 + 8)
                    context.fill(Path(roundedRect: key, cornerRadius: 3.5), with: .color(.ink))
                }
                let x = CGFloat(position) * keyWidth
                context.fill(Path(CGRect(x: x - 1, y: 0, width: 2, height: height)), with: .color(.fjord))
                let handle = CGRect(x: x - 22, y: height * 0.6 + 6, width: 44, height: 24)
                context.fill(Path(roundedRect: handle, cornerRadius: 12), with: .color(.fjord))
                context.draw(
                    Text(Self.name(split)).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white),
                    at: CGPoint(x: handle.midX, y: handle.midY))
            }
            .contentShape(.rect)
            .gesture(
                DragGesture(minimumDistance: 0).onChanged { drag in
                    let keyWidth = geometry.size.width / CGFloat(Self.whites.count)
                    move(to: Int((drag.location.x / keyWidth).rounded()))
                }
            )
        }
        .sensoryFeedback(.selection, trigger: split)
        .accessibilityElement()
        .accessibilityLabel("Hand split")
        .accessibilityValue(Self.name(split))
        .accessibilityAdjustableAction { direction in
            move(to: position + (direction == .increment ? 1 : -1))
        }
    }

    /// At least one white key stays on each side.
    private func move(to position: Int) {
        let pitch = Self.whites[min(max(position, 1), Self.whites.count - 1)]
        if pitch != split { split = pitch }
    }
}

#Preview("Settings controls") {
    @Previewable @State var split = 60
    @Previewable @State var tempo = 72.0
    @Previewable @State var time = TimeSignature()
    VStack(spacing: Spacing.s16) {
        Card {
            VStack(spacing: 0) {
                SettingsRow(title: "Tempo") { TempoStepper(bpm: $tempo) }
                RowSeparator()
                SettingsRow(title: "Time") {
                    SegmentedControl(
                        label: "Time", selection: $time, segments: TimeSignature.choices.map { .init(value: $0, title: $0.name) }
                    )
                    .frame(width: 196)
                }
                RowSeparator()
                SettingsRow(title: "Key", detail: "Detected") {
                    Text(KeyName.major(1)).textStyle(.body).foregroundStyle(.slate)
                }
            }
        }
        Card {
            VStack(spacing: 0) {
                SettingsRow(title: "Hand split", detail: "Notes below go to the left hand", minHeight: 48) {
                    Text(SplitKeyboard.name(split)).textStyle(.body).foregroundStyle(.slate)
                }
                SplitKeyboard(split: $split).frame(height: 92)
            }
            .clipShape(.rect(cornerRadius: Radius.card, style: .continuous))
        }
    }
    .padding(Spacing.cardMargin)
    .frame(maxHeight: .infinity)
    .background(.snow)
}
