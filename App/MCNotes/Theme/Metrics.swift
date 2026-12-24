import SwiftUI
import UIKit

/// The 4 pt grid of the design.
enum Spacing {
    static let s4: CGFloat = 4
    static let s8: CGFloat = 8
    static let s12: CGFloat = 12
    static let s16: CGFloat = 16
    static let s20: CGFloat = 20
    static let s24: CGFloat = 24
    static let s32: CGFloat = 32
    static let s48: CGFloat = 48

    /// Screen margin for text.
    static let textMargin: CGFloat = 20
    /// Screen margin for cards and bars.
    static let cardMargin: CGFloat = 16
    /// Widest centred column for single-column screens in regular width.
    static let columnMaxWidth: CGFloat = 520
    /// Regular width: margin for chrome, and the least and most around the score.
    static let regularChromeMargin: CGFloat = 20
    static let regularScoreMargin: ClosedRange<CGFloat> = 52...60
}

enum Size {
    /// Smallest touch target; also the height of glass and quiet buttons.
    static let touchTarget: CGFloat = 44
    static let primaryButton: CGFloat = 54
    static let paletteKey: CGFloat = 48
    static let pill: CGFloat = 30
    static let recordRing: CGFloat = 84
    static let recordDisc: CGFloat = 64
    /// The disc as a stop square while recording.
    static let recordStop: CGFloat = 30
}

/// Distance between two staff lines, by use. Compact and regular are horizontal size classes.
enum StaffSpace {
    static let readingCompact: CGFloat = 6.5
    static let readingRegular: CGFloat = 7.4
    static let editingCompact: CGFloat = 9.6
    static let editingRegular: CGFloat = 8.6
    static let incipit: CGFloat = 5
    /// The bars that appear while a recording is written down.
    static let transcribing: CGFloat = 6.2
    static let welcome: CGFloat = 8.4
}

enum Device {
    /// "iPad" or "iPhone", for copy only. Layout follows size classes, never this.
    static var name: String { UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone" }
}

enum Radius {
    static let segmented: CGFloat = 12
    static let paletteKey: CGFloat = 14
    static let palette: CGFloat = 18
    static let card: CGFloat = 22
    static let sheet: CGFloat = 36
    /// A form sheet in regular width.
    static let sheetRegular: CGFloat = 30
}

extension View {
    /// Centres the view in a column of at most 520 pt (single-column screens in regular width).
    func centredColumn() -> some View {
        frame(maxWidth: Spacing.columnMaxWidth).frame(maxWidth: .infinity)
    }
}
