import MCNotesCore
import SwiftUI

/// The balance between the recording (leading) and the score (trailing): a 4 pt Mist track with a
/// mark at the middle and a 24 pt white thumb.
struct BalanceSlider: View {
    /// 0 is the recording alone, 1 the score alone.
    @Binding var value: Double

    var body: some View {
        HStack(spacing: Spacing.s12) {
            Image(systemName: "mic").foregroundStyle(.slate)
            GeometryReader { geometry in
                let width = geometry.size.width
                ZStack(alignment: .leading) {
                    Capsule().fill(.mist).frame(height: 4)
                    Rectangle().fill(.stone).frame(width: 1.5, height: 10).offset(x: width / 2 - 0.75)
                    Circle()
                        .fill(.white)
                        .strokeBorder(.ink.opacity(0.12), lineWidth: 0.5)
                        .shadow(color: .ink.opacity(0.2), radius: 3, y: 2)
                        .frame(width: 24, height: 24)
                        .offset(x: width * value - 12)
                }
                .frame(maxHeight: .infinity)
                .contentShape(.rect)
                .gesture(
                    DragGesture(minimumDistance: 0).onChanged { drag in
                        if width > 0 { value = min(max(drag.location.x / width, 0), 1) }
                    })
            }
            // 20 pt in the layout, 44 pt to touch.
            .frame(height: Size.touchTarget)
            .padding(.vertical, -12)
            Image(systemName: "music.note").foregroundStyle(.fjord)
        }
        .font(.system(size: 18, weight: .medium))
        .accessibilityElement()
        .accessibilityLabel("Balance")
        .accessibilityValue("Recording \(Int(((1 - value) * 100).rounded())) percent, score \(Int((value * 100).rounded())) percent")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: value = min(value + 0.1, 1)
            case .decrement: value = max(value - 0.1, 0)
            @unknown default: break
            }
        }
    }
}

/// Loop, speed, previous bar, play or pause, next bar; in regular width the balance joins the row.
struct CompareTransport: View {
    let piece: Piece
    let regular: Bool
    @Binding var balance: Double
    @Binding var rate: Double
    /// The bars that repeat.
    @Binding var loop: Range<Int>?
    /// The bars in view: what Loop takes.
    let visible: Range<Int>

    private static let rates = [1, 0.75, 0.5]

    var body: some View {
        if regular {
            HStack(spacing: Spacing.s16) {
                loopPill
                speedPill
                Spacer(minLength: 0)
                playback
                Spacer(minLength: 0)
                BalanceSlider(value: $balance).frame(width: 312)
            }
        } else {
            HStack(spacing: 0) {
                loopPill
                Spacer(minLength: 0)
                playback
                Spacer(minLength: 0)
                speedPill
            }
        }
    }

    private var loopPill: some View {
        let bars = loop ?? visible
        let name = String(localized: "Loop bars \(bars.lowerBound + 1)–\(bars.upperBound)")
        return Button {
            loop = loop == nil ? visible : nil
        } label: {
            // Looping is marked by a ring, not by colour alone.
            pill(ringed: loop != nil) {
                Image(systemName: "repeat").font(.system(size: 15, weight: .semibold))
                if regular { Text(name) }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityAddTraits(loop == nil ? [] : .isSelected)
    }

    /// Steps through the speeds.
    private var speedPill: some View {
        Button {
            let index = Self.rates.firstIndex(of: rate) ?? 0
            rate = Self.rates[(index + 1) % Self.rates.count]
        } label: {
            pill { Text(rate.formatted() + "×") }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Speed")
        .accessibilityValue("\(Int(rate * 100)) percent")
    }

    /// A 36 pt glass pill with Ink content: 72 pt wide in compact width, as wide as its text in regular.
    private func pill(ringed: Bool = false, @ViewBuilder _ content: () -> some View) -> some View {
        HStack(spacing: 6) { content() }
            .textStyle(.footnote)
            .fontWeight(.semibold)
            .monospacedDigit()
            .foregroundStyle(.ink)
            .padding(.horizontal, regular ? Spacing.s16 : 0)
            .frame(minWidth: 72, minHeight: 36)
            .glassEffect(.regular.interactive(), in: .capsule)
            .overlay { if ringed { Capsule().strokeBorder(.fjord, lineWidth: 1.5) } }
            .frame(minHeight: Size.touchTarget)
            .contentShape(.rect)
    }

    /// 16 pt between the icons: each has a 44 pt touch area around 22 pt.
    private var playback: some View {
        HStack(spacing: 5) {
            BarStepButton(direction: -1, unitsPerBar: piece.unitsPerBar)
            PlayPauseButton(size: 60, iconSize: 22)
            BarStepButton(direction: 1, unitsPerBar: piece.unitsPerBar)
        }
    }
}
