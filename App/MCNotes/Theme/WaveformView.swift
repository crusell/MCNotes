import SwiftUI

/// Rounded bars from level samples (0...1). Stone for recorded, Ink for live, Fjord for processed.
/// Live input (`fit: .tail`) fades in from the leading edge and its newest bar is Lingon.
/// The view fills the size it is given; set the height with `.frame`.
struct WaveformView: View {
    /// What to draw when there are more samples than bars.
    enum Fit {
        /// The whole take, reduced to the bars that fit (peak of each bucket).
        case whole
        /// The newest samples, ending at the trailing edge. For live input.
        case tail
    }

    let levels: [Float]
    var color: Color = .stone
    var fit: Fit = .whole
    /// Fraction 0...1 of the take that is processed: bars up to it are Fjord, the rest pale.
    var progress: Double?
    /// Distance from one bar to the next.
    var step: CGFloat = 4
    var barWidth: CGFloat = 2

    var body: some View {
        Canvas { context, size in
            let capacity = max(Int(size.width / step), 0)
            let bars = Self.bars(levels, capacity: capacity, fit: fit)
            // Live input grows from the trailing edge.
            let offset = fit == .tail ? CGFloat(capacity - bars.count) * step : 0
            for (index, level) in bars.enumerated() {
                let height = max(2, CGFloat(min(max(level, 0), 1)) * (size.height - 4))
                let rect = CGRect(
                    x: offset + CGFloat(index) * step + (step - barWidth) / 2,
                    y: (size.height - height) / 2,
                    width: barWidth,
                    height: height
                )
                var fill = color
                if let progress {
                    fill = (Double(index) + 0.5) / Double(bars.count) <= progress ? .fjord : .stone.opacity(0.5)
                } else if fit == .tail {
                    let slot = Double(capacity - bars.count + index)
                    fill = index == bars.count - 1 ? .lingon : color.opacity(min(1, 0.15 + 1.1 * slot / Double(capacity)))
                }
                context.fill(Path(roundedRect: rect, cornerRadius: barWidth / 2), with: .color(fill))
            }
        }
        .accessibilityHidden(true)
    }

    static func bars(_ levels: [Float], capacity: Int, fit: Fit) -> [Float] {
        guard capacity > 0, levels.count > capacity else { return capacity > 0 ? levels : [] }
        switch fit {
        case .tail:
            return Array(levels.suffix(capacity))
        case .whole:
            return (0..<capacity).map { bar in
                let from = bar * levels.count / capacity
                let to = max((bar + 1) * levels.count / capacity, from + 1)
                return levels[from..<to].max() ?? 0
            }
        }
    }
}

#Preview("Waveform") {
    let levels: [Float] = (0..<240).map { i in
        let x = Double(i)
        return Float(0.25 + 0.75 * abs(sin(x * 0.31) * sin(x * 0.083 + 1)))
    }
    return VStack(spacing: Spacing.s32) {
        WaveformView(levels: levels).frame(height: 38)
        WaveformView(levels: levels, color: .ink, fit: .tail, step: 5, barWidth: 2.5).frame(height: 120)
        WaveformView(levels: Array(levels.prefix(30)), color: .ink, fit: .tail, step: 5, barWidth: 2.5).frame(height: 120)
        WaveformView(levels: levels, progress: 0.66).frame(height: 72)
    }
    .padding(Spacing.textMargin)
    .frame(maxHeight: .infinity)
    .background(.snow)
}
