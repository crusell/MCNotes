import CoreText
import MCNotesCore
import SwiftUI
import UIKit

/// What is shown on top of the notation.
struct ScoreMarks: Equatable {
    struct Ghost: Equatable {
        var pitch: Int
        var unit: Int
    }

    /// The playback cursor: a Fjord line with a trailing wash, at this grid unit.
    var cursorUnit: Double?
    /// The selected note: Fjord, with a ring around its head and a pale column across the staves.
    var selection: PieceNote.ID?
    /// Notes drawn in Fjord because they sound right now.
    var sounding: Set<PieceNote.ID> = []
    /// A faded notehead where a dragged note came from, joined to the selected note by a dashed line.
    /// The selected note then carries a label with its new pitch.
    var ghost: Ghost?
    /// Notes and rests are shown up to this fraction of the layout's bars; the staff is always there.
    var revealFraction = 1.0
    /// Increase Contrast is on: bar numbers are Slate, not Stone. (A draw call does not see the view's traits.)
    var highContrast = false
}

/// Draws a `ScoreLayout` with Core Graphics and the bundled Bravura font: on screen (through
/// `ScoreSystemView`), into images for incipits and into PDF pages.
///
/// Every context must have its origin at the top left with y downwards, as UIKit's renderers and
/// SwiftUI's `Canvas` give.
enum ScoreRenderer {
    /// Bravura, read from the bundle and used directly: the font is not registered with the system.
    private static let bravura: CGFont? = Bundle.main.url(forResource: "Bravura", withExtension: "otf")
        .flatMap { CGDataProvider(url: $0 as CFURL) }
        .flatMap(CGFont.init)
    /// Bravura by size. Drawing happens at every tick of the cursor.
    private static let fonts = NSCache<NSNumber, CTFont>()

    /// Bravura at a size (four staff spaces). Nil if the font is missing from the app.
    static func font(size: Double) -> CTFont? {
        if let font = fonts.object(forKey: size as NSNumber) { return font }
        guard let bravura else { return nil }
        let font = CTFontCreateWithGraphicsFont(bravura, size, nil, nil)
        fonts.setObject(font, forKey: size as NSNumber)
        return font
    }
    private static let ink = UIColor(Color.ink).cgColor
    private static let fjord = UIColor(Color.fjord).cgColor
    private static let stone = UIColor(red: 0x8B / 255, green: 0x94 / 255, blue: 0x9B / 255, alpha: 1).cgColor
    private static let slate = UIColor(Color.slate).cgColor
    private static let wash = CGGradient(
        colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
        colors: [fjord.copy(alpha: 0)!, fjord.copy(alpha: 0.14)!] as CFArray, locations: nil)

    /// An image of the whole layout on a clear background, for cached incipits.
    static func image(_ layout: ScoreLayout) -> UIImage {
        UIGraphicsImageRenderer(size: layout.size).image { draw(layout, in: $0.cgContext) }
    }

    /// Draws every system at its place in the layout, with the layout's top left at the origin. For PDF pages.
    static func draw(_ layout: ScoreLayout, in context: CGContext) {
        for (index, system) in layout.systems.enumerated() {
            context.saveGState()
            context.translateBy(x: system.frame.minX, y: system.frame.minY)
            draw(layout, system: index, in: context)
            context.restoreGState()
        }
    }

    /// Draws one system with its top left at the origin.
    static func draw(_ layout: ScoreLayout, system index: Int, in context: CGContext, marks: ScoreMarks = ScoreMarks()) {
        guard layout.systems.indices.contains(index) else { return }
        let system = layout.systems[index], sp = layout.style.staffSpace
        let barNumber = marks.highContrast ? slate : stone
        let top = system.staffTops[0], bottom = system.staffBottom
        let headWidth = (layout.style.metrics.boxes[.noteheadBlack]?.maxX ?? 1.18) * sp

        /// Draws with the origin at `point` and y upwards, as Core Text expects.
        func upright(at point: CGPoint, _ body: () -> Void) {
            context.saveGState()
            context.translateBy(x: point.x, y: point.y)
            context.scaleBy(x: 1, y: -1)
            context.textMatrix = .identity
            body()
            context.restoreGState()
        }
        func glyph(_ string: String, at point: CGPoint, size: Double, color: CGColor) {
            guard let font = font(size: size) else { return }
            let characters = Array(string.utf16)
            var glyphs = [CGGlyph](repeating: 0, count: characters.count)
            guard CTFontGetGlyphsForCharacters(font, characters, &glyphs, characters.count) else { return }
            upright(at: point) {
                context.setFillColor(color)
                CTFontDrawGlyphs(font, glyphs, [CGPoint](repeating: .zero, count: glyphs.count), glyphs.count, context)
            }
        }
        func text(_ string: String, at point: CGPoint, size: Double, style: ScoreTextStyle) {
            let font: UIFont
            switch style {
            case .tempo:
                font = .systemFont(ofSize: size, weight: .semibold)
            case .barNumber:
                let plain = UIFont.systemFont(ofSize: size).fontDescriptor
                font = UIFont(descriptor: plain.withDesign(.serif)?.withSymbolicTraits(.traitItalic) ?? plain, size: size)
            }
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: string, attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): style == .tempo ? ink : barNumber,
            ]))
            upright(at: point) {
                context.textPosition = .zero
                CTLineDraw(line, context)
            }
        }
        func fill(_ path: CGPath, _ color: CGColor, alpha: Double = 1) {
            context.addPath(path)
            context.setFillColor(color)
            context.setAlpha(alpha)
            context.fillPath()
            context.setAlpha(1)
        }
        func column(at x: Double) {
            let rect = CGRect(x: x - 1.5 * sp, y: top - 1.5 * sp, width: 3 * sp, height: bottom - top + 3 * sp)
            fill(CGPath(roundedRect: rect, cornerWidth: 0.8 * sp, cornerHeight: 0.8 * sp, transform: nil), fjord, alpha: 0.07)
        }

        let cursor = marks.cursorUnit.flatMap { layout.position(ofUnit: $0) }.flatMap { $0.system == index ? $0.x : nil }
        let selected = marks.selection.flatMap { layout.frame(of: $0) }.flatMap { $0.system == index ? $0.rect : nil }

        // Under the notation: the cursor's wash, the selection, the ghost.
        if let cursor {
            let rect = CGRect(x: cursor - 5 * sp, y: top - 1.2 * sp, width: 5 * sp, height: bottom - top + 2.4 * sp)
            if let gradient = wash {
                context.saveGState()
                context.clip(to: rect)
                context.drawLinearGradient(
                    gradient, start: CGPoint(x: rect.minX, y: 0), end: CGPoint(x: rect.maxX, y: 0), options: [])
                context.restoreGState()
            }
        }
        if let selected {
            column(at: selected.midX)
            let ring = CGPath(ellipseIn: CGRect(
                x: selected.midX - 1.35 * sp, y: selected.midY - 1.35 * sp, width: 2.7 * sp, height: 2.7 * sp), transform: nil)
            fill(ring, fjord, alpha: 0.14)
            context.addPath(ring)
            context.setStrokeColor(fjord)
            context.setLineWidth(1.25)
            context.strokePath()
        }
        if let ghost = marks.ghost,
           let place = layout.point(pitch: ghost.pitch, unit: ghost.unit, hand: marks.selection.flatMap { layout.hand(of: $0) }),
           place.system == index {
            let point = place.point
            if selected == nil { column(at: point.x) }
            glyph(Glyph.noteheadBlack.codePoint, at: CGPoint(x: point.x - headWidth / 2, y: point.y), size: 4 * sp,
                  color: fjord.copy(alpha: 0.28)!)
            if let selected, abs(selected.midY - point.y) > 1.2 * sp {
                let direction = selected.midY > point.y ? 1.0 : -1.0
                context.move(to: CGPoint(x: point.x, y: point.y + direction * 0.6 * sp))
                context.addLine(to: CGPoint(x: selected.midX, y: selected.midY - direction * 0.6 * sp))
                context.setStrokeColor(fjord.copy(alpha: 0.7)!)
                context.setLineWidth(1)
                context.setLineDash(phase: 0, lengths: [2, 3])
                context.strokePath()
                context.setLineDash(phase: 0, lengths: [])
            }
        }

        // The notation.
        let limit = Double(layout.units.lowerBound) + marks.revealFraction * Double(layout.units.count)
        for item in system.items {
            if marks.revealFraction < 1, let unit = item.unit, Double(unit) >= limit { continue }
            let live = item.note.map { $0 == marks.selection || marks.sounding.contains($0) } ?? false
            let color = live ? fjord : ink
            switch item {
            case .line(let from, let to, let width, let kind, _, _):
                context.move(to: from)
                context.addLine(to: to)
                context.setStrokeColor(color)
                context.setLineWidth(width)
                context.setAlpha(kind == .staff ? 0.5 : kind == .barline ? 0.8 : kind == .ledger ? 0.7 : 1)
                context.strokePath()
                context.setAlpha(1)
            case .glyph(let string, let at, let size, _, _), .notehead(let string, let at, let size, _, _):
                glyph(string, at: at, size: size, color: color)
            case .path(let path, _, _):
                fill(path, color)
            case .text(let string, let at, let size, let style):
                text(string, at: at, size: size, style: style)
            }
        }

        // Over the notation: the new pitch of the dragged note in a Fjord capsule above its head, and the cursor.
        if marks.ghost != nil, let selected, let id = marks.selection,
           let note = layout.notes(inSystem: index).first(where: { $0.id == id }) {
            var label = CGRect(x: selected.midX - 22, y: max(0, selected.midY - 4.6 * sp), width: 44, height: 26)
            // At the top of the system there is no room above the head: the label goes beside it.
            if label.maxY > selected.midY - 1.35 * sp { label.origin.x = selected.midX + 1.6 * sp }
            label.origin.x = min(max(label.minX, 0), max(0, system.frame.width - label.width))
            fill(CGPath(roundedRect: label, cornerWidth: 13, cornerHeight: 13, transform: nil), fjord)
            let line = CTLineCreateWithAttributedString(NSAttributedString(
                string: Piece.pitchName(note.pitch, fifths: layout.fifths, spelling: note.spelling),
                attributes: [
                    NSAttributedString.Key(kCTFontAttributeName as String): UIFont.monospacedDigitSystemFont(ofSize: 13, weight: .semibold),
                    NSAttributedString.Key(kCTForegroundColorAttributeName as String): UIColor.white.cgColor,
                ]))
            let width = CTLineGetTypographicBounds(line, nil, nil, nil)
            upright(at: CGPoint(x: label.midX - width / 2, y: label.minY + 17.5)) {
                context.textPosition = .zero
                CTLineDraw(line, context)
            }
        }
        if let cursor {
            context.move(to: CGPoint(x: cursor, y: top - 1.6 * sp))
            context.addLine(to: CGPoint(x: cursor, y: bottom + 1.6 * sp))
            context.setStrokeColor(fjord)
            context.setLineWidth(1.75)
            context.setLineCap(.round)
            context.strokePath()
            context.setLineCap(.butt)
            fill(CGPath(ellipseIn: CGRect(x: cursor - 3.2, y: top - 1.6 * sp - 3.2, width: 6.4, height: 6.4), transform: nil), fjord)
        }
    }
}
