import SwiftUI
import UIKit

/// The design palette (Design/README.md, "Colour"). Declared on `ShapeStyle` so both
/// `Color.fjord` and `.foregroundStyle(.fjord)` work.
extension ShapeStyle where Self == Color {
    /// App background, sheets.
    static var snow: Color { Color(hex: 0xF6F7F5) }
    /// Score, cards, white keys.
    static var paper: Color { Color(hex: 0xFFFFFF) }
    /// Quiet fills: segmented controls, secondary buttons.
    static var fog: Color { Color(hex: 0xEDEFEC) }
    /// Hairlines, tracks, inactive dots.
    static var mist: Color { Color(hex: 0xDFE3DF) }
    /// Secondary text, eyebrows, recorded waveform. Becomes Slate under Increase Contrast.
    static var stone: Color {
        Color(uiColor: UIColor { traits in
            UIColor(traits.accessibilityContrast == .high ? Color.slate : Color(hex: 0x8B949B))
        })
    }
    /// Body text on Snow, inactive icons.
    static var slate: Color { Color(hex: 0x55606A) }
    /// Text, notation, primary buttons, black keys.
    static var ink: Color { Color(hex: 0x161B20) }
    /// Interactive and live: selection, cursor, toggles, links.
    static var fjord: Color { Color(hex: 0x235F7A) }
    /// Left-hand notes in the piano roll.
    static var fjordLight: Color { Color(hex: 0x6E9FB2) }
    /// Selection fills, tinted pills, left-hand key range.
    static var fjordWash: Color { Color(hex: 0xE6EFF3) }
    /// Record, recording state, delete.
    static var lingon: Color { Color(hex: 0xD5492F) }
    /// Destructive button fill.
    static var lingonWash: Color { Color(hex: 0xFBE9E4) }
    /// Card and group outline: Ink at 8 %.
    static var hairline: Color { Color.ink.opacity(0.08) }
}

private extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}

#Preview("Palette") {
    let swatches: [(String, Color)] = [
        ("Snow", .snow), ("Paper", .paper), ("Fog", .fog), ("Mist", .mist),
        ("Stone", .stone), ("Slate", .slate), ("Ink", .ink), ("Fjord", .fjord),
        ("Fjord light", .fjordLight), ("Fjord wash", .fjordWash),
        ("Lingon", .lingon), ("Lingon wash", .lingonWash),
    ]
    return List(swatches, id: \.0) { name, color in
        HStack(spacing: Spacing.s12) {
            Circle().fill(color).stroke(.hairline, lineWidth: 0.5).frame(width: 44, height: 44)
            Text(name).textStyle(.body)
        }
    }
}
