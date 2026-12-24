import SwiftUI

/// Section label: 11 pt semibold caps, Stone unless another colour is given.
struct Eyebrow: View {
    let text: Text
    var color: Color = .stone

    init(_ text: LocalizedStringKey, color: Color = .stone) {
        self.text = Text(text)
        self.color = color
    }

    /// Text that is already in the user's language: a name, a date, a line made elsewhere.
    init(verbatim text: String, color: Color = .stone) {
        self.text = Text(text)
        self.color = color
    }

    var body: some View {
        text.textStyle(.eyebrow).foregroundStyle(color)
    }
}

/// Paper container with radius 22 and a hairline. No shadow. The caller sets the padding.
struct Card<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        content
            .background(.paper, in: .rect(cornerRadius: Radius.card, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                    .strokeBorder(.hairline, lineWidth: 0.5)
            }
    }
}

/// 30 pt tinted capsule label. Fjord on Fjord wash by default; pass Fog and Ink for the quiet variant.
struct Pill: View {
    let title: Text
    var systemImage: String?
    var foreground: Color = .fjord
    var background: Color = .fjordWash

    init(_ title: LocalizedStringKey, systemImage: String? = nil, foreground: Color = .fjord, background: Color = .fjordWash) {
        self.init(title: Text(title), systemImage: systemImage, foreground: foreground, background: background)
    }

    /// Text that is not translated: a time signature.
    init(verbatim title: String, systemImage: String? = nil, foreground: Color = .fjord, background: Color = .fjordWash) {
        self.init(title: Text(verbatim: title), systemImage: systemImage, foreground: foreground, background: background)
    }

    private init(title: Text, systemImage: String?, foreground: Color, background: Color) {
        self.title = title
        self.systemImage = systemImage
        self.foreground = foreground
        self.background = background
    }

    var body: some View {
        HStack(spacing: 6) {
            if let systemImage {
                Image(systemName: systemImage)
            }
            title.lineLimit(1)
        }
        .textStyle(.footnote)
        .fontWeight(.semibold)
        .foregroundStyle(foreground)
        .padding(.horizontal, Spacing.s12)
        .frame(minHeight: Size.pill)
        .background(background, in: .capsule)
    }
}

/// A pill as a control. It looks 30 pt high and takes touches over 44 pt.
struct PillButton: View {
    let pill: Pill
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            pill
                .frame(minWidth: Size.touchTarget, minHeight: Size.touchTarget)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

/// A Fjord icon with a line of callout text: the promises on the first-run screens.
struct AssuranceRow: View {
    let systemImage: String
    let text: LocalizedStringKey
    var iconSize: CGFloat = 18
    var minHeight: CGFloat = 34

    var body: some View {
        HStack(spacing: Spacing.s12) {
            Image(systemName: systemImage)
                .font(.system(size: iconSize, weight: .medium))
                .foregroundStyle(.fjord)
                .frame(width: 22)
            Text(text).textStyle(.callout).foregroundStyle(.ink).multilineTextAlignment(.leading)
        }
        .frame(minHeight: minHeight)
        .accessibilityElement(children: .combine)
    }
}

#Preview("Labels") {
    VStack(alignment: .leading, spacing: Spacing.s24) {
        Eyebrow("Today")
        Eyebrow("Recording", color: .lingon)
        HStack(spacing: Spacing.s8) {
            Pill("Transcribe", systemImage: "wand.and.sparkles")
            Pill("Tap tempo", foreground: .ink, background: .fog)
            PillButton(pill: Pill(verbatim: "4/4", foreground: .ink, background: .fog)) {}
        }
        AssuranceRow(systemImage: "lock", text: "Offline. Nothing leaves your \(Device.name).")
        Card {
            VStack(alignment: .leading, spacing: Spacing.s4) {
                Text("First Snow").textStyle(.headline).foregroundStyle(.ink)
                Text("G major · 4/4 · 72 · 8 bars").textStyle(.footnote).foregroundStyle(.stone)
            }
            .padding(Spacing.s16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
    .padding(Spacing.cardMargin)
    .frame(maxHeight: .infinity)
    .background(.snow)
}
