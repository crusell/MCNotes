import MCNotesCore
import SwiftUI

/// The transport of the score (design sections 04 and 10): a glass panel with the scrubber, the
/// tempo pill, previous bar, play or pause, next bar and the Compare pill. In regular width it is
/// one capsule row, and Compare is in the toolbar.
struct TransportPanel: View {
    let piece: Piece
    let regular: Bool
    let onCompare: () -> Void

    @Environment(PlaybackEngine.self) private var engine
    /// The scrubber paused the playback and starts it again when it is let go.
    @State private var resumes = false

    /// Grid units per second as written.
    private var unitsPerSecond: Double { piece.unitsPerSecond }
    private var bar: Double { Double(piece.unitsPerBar) }

    @Environment(\.verticalSizeClass) private var height
    private var short: Bool { height == .compact }

    var body: some View {
        Group {
            if regular {
                HStack(spacing: Spacing.s16) {
                    PlayPauseButton(size: 48)
                    position
                    tempoPill
                }
                .padding(.leading, Spacing.s12)
                .padding(.trailing, 22)
                // Higher with large text.
                .frame(minHeight: 72)
                .frame(maxWidth: 460)
                .glassEffect(.regular, in: .capsule)
                .padding(.bottom, 14)
            } else if short {
                // A phone on its side: one row, so that the score keeps the height.
                HStack(spacing: Spacing.s12) {
                    tempoPill
                    HStack(spacing: 5) {
                        BarStepButton(direction: -1, unitsPerBar: piece.unitsPerBar)
                        PlayPauseButton(size: 44)
                        BarStepButton(direction: 1, unitsPerBar: piece.unitsPerBar)
                    }
                    position
                    compareButton
                }
                .padding(.horizontal, 18)
                .frame(minHeight: 60)
                .glassEffect(.regular, in: .capsule)
                .padding(.horizontal, Spacing.s12)
            } else {
                VStack(spacing: 6) {
                    position
                    HStack(spacing: 0) {
                        tempoPill
                        Spacer(minLength: 0)
                        // 16 pt between the icons: each has a 44 pt touch area around 22 pt.
                        HStack(spacing: 5) {
                            BarStepButton(direction: -1, unitsPerBar: piece.unitsPerBar)
                            PlayPauseButton(size: 52)
                            BarStepButton(direction: 1, unitsPerBar: piece.unitsPerBar)
                        }
                        Spacer(minLength: 0)
                        compareButton
                    }
                }
                .padding(.top, Spacing.s16)
                .padding(.horizontal, 18)
                .padding(.bottom, Spacing.s8)
                // Higher with large text.
                .frame(minHeight: 112, alignment: .top)
                .glassEffect(.regular, in: .rect(cornerRadius: 34, style: .continuous))
                .padding(.horizontal, Spacing.s12)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, Spacing.s8)
    }

    private var compareButton: some View {
        Button(action: onCompare) {
            pill { Image(systemName: "waveform").font(.system(size: 15, weight: .semibold)) }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Compare with the recording")
    }

    /// Elapsed time, scrubber, length.
    private var position: some View {
        HStack(spacing: regular ? Spacing.s16 : Spacing.s8) {
            Text((engine.positionUnits / unitsPerSecond).clockText)
                .textStyle(.footnote)
                .fontWeight(.medium)
                .foregroundStyle(.ink)
            Scrubber(
                fraction: engine.lengthUnits > 0 ? engine.positionUnits / engine.lengthUnits : 0,
                bar: Int(engine.positionUnits / bar) + 1, barCount: piece.barCount,
                onSeek: { fraction in
                    // Silent while the thumb moves: seeking a playing engine starts every source again.
                    if engine.isPlaying {
                        resumes = true
                        engine.pause()
                    }
                    engine.seek(toUnit: fraction * engine.lengthUnits)
                },
                onRelease: {
                    // At the very end there is nothing left to play; play() would start over.
                    if resumes, engine.positionUnits < engine.lengthUnits - 0.01 { engine.play() }
                    resumes = false
                },
                onStep: { engine.seek(toUnit: engine.positionUnits + Double($0) * bar) })
            Text((engine.lengthUnits / unitsPerSecond).clockText).textStyle(.footnote).foregroundStyle(.stone)
        }
        .monospacedDigit()
    }

    /// The tempo as written.
    private var tempoPill: some View {
        pill {
            Text("♩ \(Int(piece.bpm.rounded()))")
                .textStyle(.footnote)
                .fontWeight(.semibold)
                .monospacedDigit()
        }
        .accessibilityElement()
        .accessibilityLabel("Tempo")
        .accessibilityValue("\(Int(piece.bpm.rounded())) beats per minute")
    }

    /// A 30 pt quiet pill, 64 pt wide; 44 pt high to touch where it is a button.
    private func pill(@ViewBuilder _ content: () -> some View) -> some View {
        content()
            .foregroundStyle(.ink)
            .frame(minWidth: 64, minHeight: Size.pill)
            .background(.ink.opacity(0.06), in: .capsule)
            .frame(minHeight: Size.touchTarget)
            .contentShape(.rect)
    }

}

/// Play or pause: a white icon on an Ink disc. The transports of the score and of Compare.
struct PlayPauseButton: View {
    let size: CGFloat
    var iconSize: CGFloat = 20

    @Environment(PlaybackEngine.self) private var engine

    var body: some View {
        Button {
            if engine.isPlaying {
                engine.pause()
            } else {
                engine.play()
            }
        } label: {
            Image(systemName: engine.isPlaying ? "pause.fill" : "play.fill")
                .font(.system(size: iconSize, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .background(.ink, in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(engine.isPlaying ? "Pause" : "Play")
    }
}

/// Previous bar (-1) or next bar (1): a 22 pt icon in a 44 pt touch area.
struct BarStepButton: View {
    let direction: Int
    let unitsPerBar: Int

    @Environment(PlaybackEngine.self) private var engine

    var body: some View {
        Button {
            engine.stepBar(direction, unitsPerBar: unitsPerBar)
        } label: {
            Image(systemName: direction < 0 ? "backward.end.fill" : "forward.end.fill")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.ink)
                .frame(width: Size.touchTarget, height: Size.touchTarget)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(direction < 0 ? "Previous bar" : "Next bar")
    }
}

/// The scrubber of the mockup: a 4 pt track, Fjord up to a 16 pt white thumb.
private struct Scrubber: View {
    /// 0...1
    let fraction: Double
    /// Where the thumb is, for VoiceOver.
    let bar: Int
    let barCount: Int
    let onSeek: (Double) -> Void
    /// The drag ended, or was cancelled.
    let onRelease: () -> Void
    /// A step back (-1) or forward (1), for VoiceOver.
    let onStep: (Int) -> Void
    @GestureState private var dragging = false

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let x = width * min(max(fraction, 0), 1)
            ZStack(alignment: .leading) {
                Capsule().fill(.ink.opacity(0.12)).frame(height: 4)
                Capsule().fill(.fjord).frame(width: x, height: 4)
                Circle()
                    .fill(.white)
                    .strokeBorder(.ink.opacity(0.12), lineWidth: 0.5)
                    .shadow(color: .ink.opacity(0.2), radius: 3, y: 2)
                    .frame(width: 16, height: 16)
                    .offset(x: x - 8)
            }
            .frame(maxHeight: .infinity)
            .contentShape(.rect)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .updating($dragging) { _, dragging, _ in dragging = true }
                    .onChanged { drag in
                        if width > 0 { onSeek(min(max(drag.location.x / width, 0), 1)) }
                    })
        }
        .onChange(of: dragging) {
            if !dragging { onRelease() }
        }
        // 20 pt in the layout, 44 pt to touch.
        .frame(height: Size.touchTarget)
        .padding(.vertical, -12)
        .accessibilityElement()
        .accessibilityLabel("Position")
        .accessibilityValue("Bar \(bar) of \(barCount)")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: onStep(1)
            case .decrement: onStep(-1)
            @unknown default: break
            }
        }
    }
}
