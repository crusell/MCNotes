import SwiftUI

/// The type table of the design (Design/README.md, "Type").
/// SF Pro for interface, New York (`.serif`) for titles.
enum TextStyle: CaseIterable {
    case hero, display, scoreTitle, title, headline, body, callout, footnote, eyebrow, timer

    var size: CGFloat {
        switch self {
        case .hero: 44
        case .display: 34
        case .scoreTitle: 30
        case .title: 24
        case .headline, .body: 17
        case .callout: 15
        case .footnote: 13
        case .eyebrow: 11
        case .timer: 92
        }
    }

    var lineHeight: CGFloat {
        switch self {
        case .hero: 48
        case .display: 40
        case .scoreTitle: 36
        case .title: 30
        case .headline: 22
        case .body: 24
        case .callout: 20
        case .footnote: 18
        case .eyebrow: 14
        case .timer: 100
        }
    }

    var weight: Font.Weight {
        switch self {
        case .hero, .display, .scoreTitle, .title, .headline, .eyebrow: .semibold
        case .body, .callout, .footnote: .regular
        case .timer: .ultraLight
        }
    }

    var design: Font.Design {
        switch self {
        case .hero, .display, .scoreTitle, .title: .serif
        default: .default
        }
    }

    /// Letter spacing in em, from the mockup CSS.
    var tracking: CGFloat {
        switch self {
        case .hero: -0.02
        case .display, .scoreTitle: -0.015
        case .title, .headline, .body: -0.01
        case .callout, .footnote: 0
        case .eyebrow: 0.09
        case .timer: -0.03
        }
    }

    /// The Dynamic Type style this one scales with. The timer does not scale.
    var relativeTo: Font.TextStyle? {
        switch self {
        case .hero, .display: .largeTitle
        case .scoreTitle: .title
        case .title: .title2
        case .headline: .headline
        case .body: .body
        case .callout: .callout
        case .footnote: .footnote
        case .eyebrow: .caption2
        case .timer: nil
        }
    }

    func font(scale: CGFloat = 1) -> Font {
        let font = Font.system(size: size * scale, weight: weight, design: design)
        return self == .timer ? font.monospacedDigit() : font
    }
}

private struct TextStyleModifier: ViewModifier {
    let style: TextStyle
    @ScaledMetric private var scaled: CGFloat = 1

    init(style: TextStyle) {
        self.style = style
        _scaled = ScaledMetric(wrappedValue: 1, relativeTo: style.relativeTo ?? .body)
    }

    func body(content: Content) -> some View {
        let scale = style.relativeTo == nil ? 1 : scaled
        content
            .font(style.font(scale: scale))
            .tracking(style.tracking * style.size * scale)
            .lineHeight(.exact(points: style.lineHeight * scale))
            .textCase(style == .eyebrow ? .uppercase : nil)
    }
}

extension View {
    /// Applies a type style of the design: font, tracking, line height and Dynamic Type scaling.
    func textStyle(_ style: TextStyle) -> some View {
        modifier(TextStyleModifier(style: style))
    }
}

#Preview("Type") {
    ScrollView {
        VStack(alignment: .leading, spacing: Spacing.s16) {
            Text("Play it.\nRead it back.").textStyle(.hero)
            Text("Library").textStyle(.display)
            Text("First Snow").textStyle(.scoreTitle)
            Text("Nothing written yet").textStyle(.title)
            Text("Headline").textStyle(.headline)
            Text("Record your piano. Get sheet music you can correct, play back and share.").textStyle(.body)
            Text("Offline. Nothing leaves your iPhone.").textStyle(.callout)
            Text("G major · 4/4 · 72 · 8 bars").textStyle(.footnote).foregroundStyle(.stone)
            Text("Recording").textStyle(.eyebrow).foregroundStyle(.stone)
            Text("1:07").textStyle(.timer)
        }
        .foregroundStyle(.ink)
        .padding(Spacing.textMargin)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    .background(.snow)
}
