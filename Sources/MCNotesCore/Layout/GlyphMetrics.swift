import CoreGraphics
import Foundation

/// The notation glyphs the layout uses. The raw value is the SMuFL glyph name.
public enum Glyph: String, CaseIterable, Sendable {
    case brace, gClef, fClef
    case noteheadWhole, noteheadHalf, noteheadBlack
    case accidentalFlat, accidentalNatural, accidentalSharp
    case restWhole, restHalf, restQuarter, rest8th, rest16th
    case flag8thUp, flag8thDown, flag16thUp, flag16thDown
    case augmentationDot, metNoteQuarterUp
    case timeSig0, timeSig1, timeSig2, timeSig3, timeSig4, timeSig5, timeSig6, timeSig7, timeSig8, timeSig9

    /// The SMuFL code point, as the string to draw with a SMuFL font.
    public var codePoint: String {
        let scalar: UInt32
        switch self {
        case .brace: scalar = 0xE000
        case .gClef: scalar = 0xE050
        case .fClef: scalar = 0xE062
        case .noteheadWhole: scalar = 0xE0A2
        case .noteheadHalf: scalar = 0xE0A3
        case .noteheadBlack: scalar = 0xE0A4
        case .accidentalFlat: scalar = 0xE260
        case .accidentalNatural: scalar = 0xE261
        case .accidentalSharp: scalar = 0xE262
        case .restWhole: scalar = 0xE4E3
        case .restHalf: scalar = 0xE4E4
        case .restQuarter: scalar = 0xE4E5
        case .rest8th: scalar = 0xE4E6
        case .rest16th: scalar = 0xE4E7
        case .flag8thUp: scalar = 0xE240
        case .flag8thDown: scalar = 0xE241
        case .flag16thUp: scalar = 0xE242
        case .flag16thDown: scalar = 0xE243
        case .augmentationDot: scalar = 0xE1E7
        case .metNoteQuarterUp: scalar = 0xECA5
        case .timeSig0, .timeSig1, .timeSig2, .timeSig3, .timeSig4, .timeSig5, .timeSig6, .timeSig7, .timeSig8, .timeSig9:
            scalar = 0xE080 + UInt32(Glyph.digits.firstIndex(of: self)!)
        }
        return String(Unicode.Scalar(scalar)!)
    }

    static let digits: [Glyph] = [.timeSig0, .timeSig1, .timeSig2, .timeSig3, .timeSig4, .timeSig5, .timeSig6, .timeSig7, .timeSig8, .timeSig9]
}

/// What the layout needs to know about the notation font. All values are in staff spaces, y upwards,
/// as in the SMuFL metadata file of the font. The font is drawn at a size of 4 staff spaces.
public struct GlyphMetrics: Equatable, Sendable {
    /// A glyph's bounding box relative to its origin.
    public struct Box: Equatable, Sendable {
        public var minX, minY, maxX, maxY: Double
        public init(_ minX: Double, _ minY: Double, _ maxX: Double, _ maxY: Double) {
            (self.minX, self.minY, self.maxX, self.maxY) = (minX, minY, maxX, maxY)
        }
    }

    public var boxes: [Glyph: Box]
    /// Where a stem meets a black or half notehead: the bottom right of an up-stem, the top left of a down-stem.
    public var stemUpSE: CGPoint
    public var stemDownNW: CGPoint
    // Line thicknesses and distances (`engravingDefaults`).
    public var staffLine, stem, beam, beamSpacing, legerLine, legerExtension: Double
    public var thinBarline, thickBarline, barlineSeparation, tieEndpoint, tieMidpoint: Double

    func width(_ glyph: Glyph) -> Double { boxes[glyph]?.maxX ?? 1 }

    /// Reads a SMuFL metadata file (`bravura_metadata.json`). Nil if a glyph or value the layout uses is missing.
    public init?(smuflMetadata data: Data) {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let defaults = root["engravingDefaults"] as? [String: Any],
              let allBoxes = root["glyphBBoxes"] as? [String: [String: [Double]]],
              let anchors = (root["glyphsWithAnchors"] as? [String: [String: [Double]]])?[Glyph.noteheadBlack.rawValue],
              let up = anchors["stemUpSE"], up.count == 2, let down = anchors["stemDownNW"], down.count == 2
        else { return nil }

        var boxes: [Glyph: Box] = [:]
        for glyph in Glyph.allCases {
            guard let box = allBoxes[glyph.rawValue], let sw = box["bBoxSW"], sw.count == 2,
                  let ne = box["bBoxNE"], ne.count == 2 else { return nil }
            boxes[glyph] = Box(sw[0], sw[1], ne[0], ne[1])
        }
        var values: [Double] = []
        for key in ["staffLineThickness", "stemThickness", "beamThickness", "beamSpacing", "legerLineThickness",
                    "legerLineExtension", "thinBarlineThickness", "thickBarlineThickness", "thinThickBarlineSeparation",
                    "tieEndpointThickness", "tieMidpointThickness"] {
            guard let value = defaults[key] as? Double else { return nil }
            values.append(value)
        }
        self.init(
            boxes: boxes, stemUpSE: CGPoint(x: up[0], y: up[1]), stemDownNW: CGPoint(x: down[0], y: down[1]),
            staffLine: values[0], stem: values[1], beam: values[2], beamSpacing: values[3], legerLine: values[4],
            legerExtension: values[5], thinBarline: values[6], thickBarline: values[7], barlineSeparation: values[8],
            tieEndpoint: values[9], tieMidpoint: values[10])
    }

    public init(
        boxes: [Glyph: Box], stemUpSE: CGPoint, stemDownNW: CGPoint, staffLine: Double, stem: Double, beam: Double,
        beamSpacing: Double, legerLine: Double, legerExtension: Double, thinBarline: Double, thickBarline: Double,
        barlineSeparation: Double, tieEndpoint: Double, tieMidpoint: Double
    ) {
        self.boxes = boxes
        self.stemUpSE = stemUpSE
        self.stemDownNW = stemDownNW
        self.staffLine = staffLine
        self.stem = stem
        self.beam = beam
        self.beamSpacing = beamSpacing
        self.legerLine = legerLine
        self.legerExtension = legerExtension
        self.thinBarline = thinBarline
        self.thickBarline = thickBarline
        self.barlineSeparation = barlineSeparation
        self.tieEndpoint = tieEndpoint
        self.tieMidpoint = tieMidpoint
    }

    /// Bravura 1.392, copied from the `bravura_metadata.json` that the app bundles with the font.
    /// A test compares this table with that file.
    public static let bravura = GlyphMetrics(
        boxes: [
            .brace: Box(0.0, -0.002531, 0.277415, 4.00244),
            .gClef: Box(0.0, -2.632, 2.684, 4.392),
            .fClef: Box(-0.02, -2.54, 2.736, 1.048),
            .noteheadWhole: Box(0.0, -0.5, 1.688, 0.5),
            .noteheadHalf: Box(0.0, -0.5, 1.18, 0.5),
            .noteheadBlack: Box(0.0, -0.5, 1.18, 0.5),
            .accidentalFlat: Box(0.0, -0.7, 0.904, 1.756),
            .accidentalNatural: Box(0.0, -1.34, 0.672, 1.364),
            .accidentalSharp: Box(0.0, -1.392, 0.996, 1.4),
            .restWhole: Box(0.0, -0.54, 1.128, 0.036),
            .restHalf: Box(0.0, -0.008, 1.128, 0.568),
            .restQuarter: Box(0.004, -1.5, 1.08, 1.492),
            .rest8th: Box(0.0, -1.004, 0.988, 0.696),
            .rest16th: Box(0.0, -2.0, 1.28, 0.716),
            .flag8thUp: Box(0.0, -3.24, 1.056, 0.036),
            .flag8thDown: Box(0.0, -0.056, 1.224, 3.232),
            .flag16thUp: Box(0.0, -3.252, 1.116, 0.008),
            .flag16thDown: Box(0.0, -0.036, 1.164, 3.248026),
            .augmentationDot: Box(0.0, -0.2, 0.4, 0.2),
            .metNoteQuarterUp: Box(0.0, -0.564, 1.328, 2.752),
            .timeSig0: Box(0.08, -1.0, 1.8, 1.004),
            .timeSig1: Box(0.08, -1.0, 1.256, 1.004),
            .timeSig2: Box(0.08, -1.028, 1.704, 1.016),
            .timeSig3: Box(0.08, -1.004, 1.604, 0.996),
            .timeSig4: Box(0.08, -1.0, 1.8, 1.004),
            .timeSig5: Box(0.08, -1.004, 1.532, 0.984),
            .timeSig6: Box(0.08, -0.996, 1.656, 1.004),
            .timeSig7: Box(0.08, -1.0, 1.684, 0.996),
            .timeSig8: Box(0.08, -1.036, 1.664, 1.036),
            .timeSig9: Box(0.08, -0.996, 1.656, 1.004),
        ],
        stemUpSE: CGPoint(x: 1.18, y: 0.168), stemDownNW: CGPoint(x: 0.0, y: -0.168),
        staffLine: 0.13, stem: 0.12, beam: 0.5, beamSpacing: 0.25, legerLine: 0.16, legerExtension: 0.4,
        thinBarline: 0.16, thickBarline: 0.5, barlineSeparation: 0.4, tieEndpoint: 0.1, tieMidpoint: 0.22)
}
