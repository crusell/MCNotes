import CoreGraphics
import Foundation

/// How a score is drawn. `staffSpace` is the distance between two staff lines in points; everything scales with it.
public struct ScoreStyle: Equatable, Sendable {
    public var staffSpace: Double
    /// One staff instead of the grand staff: the right hand in the treble clef
    /// (or the left hand in the bass clef when the right hand has no notes). For incipits.
    public var singleStaff: Bool
    /// The number of the first bar above every system but the first.
    public var showBarNumbers: Bool
    /// "quarter = 72" above the first bar of the piece.
    public var showTempo: Bool
    /// The thin and thick line after the last bar of the piece. Off while the piece is still being written.
    public var showFinalBarline: Bool
    /// Metrics of the notation font the items will be drawn with.
    public var metrics: GlyphMetrics

    public init(
        staffSpace: Double, singleStaff: Bool = false, showBarNumbers: Bool = false, showTempo: Bool = false,
        showFinalBarline: Bool = true, metrics: GlyphMetrics = .bravura
    ) {
        self.showFinalBarline = showFinalBarline
        self.staffSpace = staffSpace
        self.singleStaff = singleStaff
        self.showBarNumbers = showBarNumbers
        self.showTempo = showTempo
        self.metrics = metrics
    }
}

public enum ScoreLineKind: Sendable {
    /// Drawn at 50 % so that noteheads carry the page; barlines at 80 %, ledger lines at 70 %, stems in full.
    case staff, barline, ledger, stem
}

public enum ScoreTextStyle: Sendable {
    /// Italic serif, Stone.
    case barNumber
    /// Semibold interface font, Ink.
    case tempo
}

/// One thing to draw. Coordinates are points in the system's own space: origin at the top left of
/// the system's frame, y downwards.
///
/// `note`: the note the item belongs to, so that it can take the colour of a selected or sounding note.
/// `unit`: the grid unit where the item's music starts; nil for what is always there (staff, clefs,
/// barlines). A renderer that reveals the score up to a point hides items whose unit is past it.
public enum ScoreItem {
    /// A stroked straight line with butt ends.
    case line(from: CGPoint, to: CGPoint, width: Double, kind: ScoreLineKind, note: PieceNote.ID?, unit: Int?)
    /// A SMuFL code point drawn with the notation font at `size` points (4 staff spaces, except the
    /// brace and the tempo note), with the glyph's origin (left end of its baseline) at `at`.
    case glyph(String, at: CGPoint, size: Double, note: PieceNote.ID?, unit: Int?)
    /// As `glyph`, for a notehead. `at` is the left end of the head on its line or space.
    case notehead(String, at: CGPoint, size: Double, note: PieceNote.ID, unit: Int)
    /// A filled shape: a beam or a tie.
    case path(CGPath, note: PieceNote.ID?, unit: Int?)
    /// Text with the left end of its baseline at `at`.
    case text(String, at: CGPoint, size: Double, style: ScoreTextStyle)

    public var note: PieceNote.ID? {
        switch self {
        case .line(_, _, _, _, let note, _), .glyph(_, _, _, let note, _), .path(_, let note, _): return note
        case .notehead(_, _, _, let note, _): return note
        case .text: return nil
        }
    }

    public var unit: Int? {
        switch self {
        case .line(_, _, _, _, _, let unit), .glyph(_, _, _, _, let unit), .path(_, _, let unit): return unit
        case .notehead(_, _, _, _, let unit): return unit
        case .text: return nil
        }
    }
}

/// One line of music across the page.
public struct ScoreSystem {
    /// In the layout's space. Systems are stacked from the top with no space between: margins are inside the frame.
    public let frame: CGRect
    /// In drawing order.
    public let items: [ScoreItem]
    /// The bars on this system (bar 0 is the first of the piece).
    public let bars: Range<Int>
    /// The y of the top line of each staff, in the system's space.
    public let staffTops: [Double]
    /// The y of the lowest staff line.
    public let staffBottom: Double

    /// The x where the first bar starts, and the width of each bar.
    let barsX: Double
    let barWidth: Double
}

/// What is at a point of a system.
public enum ScoreHit: Equatable, Sendable {
    /// A notehead within two staff spaces: the nearest one.
    case note(PieceNote.ID)
    /// Otherwise the staff position: the nearest grid unit, and the pitch of the nearest line or
    /// space of the nearest staff as the key signature writes it.
    case staff(unit: Int, pitch: Int, hand: Hand)
}
