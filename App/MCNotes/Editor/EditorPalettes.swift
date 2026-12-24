import CoreText
import MCNotesCore
import SwiftUI
import UIKit

// MARK: Palette

/// A row of 48 pt keys on Paper with radius 18 and a hairline. The chosen key is Ink.
struct Palette<Keys: View>: View {
    @ViewBuilder let keys: Keys

    var body: some View {
        HStack(spacing: 2) { keys }
            .padding(4)
            .background(.paper, in: .rect(cornerRadius: Radius.palette, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: Radius.palette, style: .continuous).strokeBorder(.hairline, lineWidth: 0.5) }
    }
}

/// The thin line between groups of keys in a palette.
struct PaletteSeparator: View {
    var body: some View {
        Rectangle().fill(.ink.opacity(0.14)).frame(width: 0.5, height: 28)
    }
}

/// What a palette key shows.
enum PaletteSymbol {
    /// Notation, as SMuFL code points drawn with Bravura.
    case notation(String)
    /// A sign in the interface font, 20 pt medium: ♯ ♭ ♮.
    case sign(String)
    /// Small capitals-like label, 12 pt semibold: RH, LH.
    case label(String)
    case icon(String)
    /// The tie, drawn as in the mockup.
    case tie

    static let whole = notation("\u{E1D2}"), half = notation("\u{E1D3}"), quarter = notation("\u{E1D5}")
    static let eighth = notation("\u{E1D7}"), sixteenth = notation("\u{E1D9}")
    static let dotted = notation("\u{E1D5}\u{E1E7}"), rest = notation("\u{E4E5}")
}

struct PaletteKey: View {
    let symbol: PaletteSymbol
    let name: LocalizedStringKey
    var on = false
    var color: Color = .ink
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled
    /// The signs and labels follow Dynamic Type as far as the 48 pt key has room.
    @ScaledMetric(relativeTo: .body) private var scaled: CGFloat = 1

    var body: some View {
        let foreground = on ? Color.white : enabled ? color : Color.stone.opacity(0.5)
        let scale = min(scaled, 1.5)
        Button(action: action) {
            Group {
                switch symbol {
                case .notation(let glyphs): NotationIcon(glyphs: glyphs, color: foreground)
                case .sign(let sign): Text(sign).font(.system(size: 20 * scale, weight: .medium))
                case .label(let label): Text(label).font(.system(size: 12 * scale, weight: .semibold)).tracking(0.48 * scale)
                case .icon(let systemName): Image(systemName: systemName).font(.system(size: 18, weight: .medium))
                case .tie: TieIcon()
                }
            }
            .foregroundStyle(foreground)
            .frame(maxWidth: .infinity, minHeight: Size.paletteKey)
            .background(on ? Color.ink : .clear, in: .rect(cornerRadius: Radius.paletteKey, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Notation glyphs drawn with the bundled Bravura font, centred in 22 x 32 pt.
private struct NotationIcon: View {
    let glyphs: String
    let color: Color

    var body: some View {
        Canvas { context, size in
            // The staff space of the mockup's icons is 6.2 pt; the font is four staff spaces.
            guard let font = ScoreRenderer.font(size: 24.8) else { return }
            let characters = Array(glyphs.utf16)
            var glyphs = [CGGlyph](repeating: 0, count: characters.count)
            guard CTFontGetGlyphsForCharacters(font, characters, &glyphs, characters.count) else { return }
            var advances = [CGSize](repeating: .zero, count: glyphs.count)
            var boxes = [CGRect](repeating: .zero, count: glyphs.count)
            CTFontGetAdvancesForGlyphs(font, .horizontal, glyphs, &advances, glyphs.count)
            CTFontGetBoundingRectsForGlyphs(font, .horizontal, glyphs, &boxes, glyphs.count)
            var positions: [CGPoint] = [], x = 0.0, bounds = CGRect.null
            for index in glyphs.indices {
                positions.append(CGPoint(x: x, y: 0))
                bounds = bounds.union(boxes[index].offsetBy(dx: x, dy: 0))
                x += advances[index].width + 2
            }
            context.withCGContext { cg in
                // Core Text draws with y upwards.
                cg.translateBy(x: size.width / 2 - bounds.midX, y: size.height / 2 + bounds.midY)
                cg.scaleBy(x: 1, y: -1)
                cg.textMatrix = .identity
                cg.setFillColor(UIColor(color).cgColor)
                CTFontDrawGlyphs(font, glyphs, positions, glyphs.count, cg)
            }
        }
        .frame(width: 22, height: 32)
    }
}

/// The mockup's tie icon: a shallow curve, 1.7 pt, in a 22 pt box.
private struct TieIcon: View {
    var body: some View {
        Path { path in
            path.move(to: CGPoint(x: 4, y: 9.5))
            path.addCurve(to: CGPoint(x: 20, y: 9.5), control1: CGPoint(x: 8, y: 16), control2: CGPoint(x: 16, y: 16))
        }
        .stroke(style: StrokeStyle(lineWidth: 1.7, lineCap: .round))
        .frame(width: 22, height: 22)
    }
}

// MARK: The keys

/// Whole, half, quarter, eighth, sixteenth: the length of the selected note, or of the next added one.
struct DurationKeys: View {
    let model: EditorModel

    private static let values: [(units: Int, symbol: PaletteSymbol, name: LocalizedStringKey)] = [
        (16, .whole, "Whole note"), (8, .half, "Half note"), (4, .quarter, "Quarter note"), (2, .eighth, "Eighth note"),
        (1, .sixteenth, "Sixteenth note"),
    ]

    var body: some View {
        let value = EditorModel.value(of: model.duration)
        ForEach(Self.values, id: \.units) { key in
            PaletteKey(symbol: key.symbol, name: key.name, on: value?.base == key.units) {
                model.setDuration(value?.dotted == true && key.units > 1 ? key.units * 3 / 2 : key.units)
            }
        }
    }
}

struct DotKey: View {
    let model: EditorModel

    var body: some View {
        PaletteKey(symbol: .dotted, name: "Dotted", on: EditorModel.value(of: model.duration)?.dotted == true) { model.toggleDot() }
            .disabled(!model.canDot)
    }
}

struct RestKey: View {
    let model: EditorModel

    var body: some View {
        PaletteKey(symbol: .rest, name: "Rest: remove the note") {
            if let id = model.selection { model.remove(id) }
        }
        .disabled(model.selected == nil)
    }
}

struct TieKey: View {
    let model: EditorModel

    var body: some View {
        PaletteKey(symbol: .tie, name: "Tie: make the note longer") { model.tie() }
            .disabled(model.selected == nil)
    }
}

struct AccidentalKeys: View {
    let model: EditorModel

    var body: some View {
        let signs: [(alter: Int, sign: String, name: LocalizedStringKey)] = [(1, "♯", "Sharp"), (-1, "♭", "Flat"), (0, "♮", "Natural")]
        ForEach(signs, id: \.alter) { key in
            PaletteKey(symbol: .sign(key.sign), name: key.name, on: key.alter != 0 && model.accidental == key.alter) {
                model.setAccidental(key.alter)
            }
            // Also off where the sign cannot be written: flat on F or C, sharp on E or B.
            .disabled(!model.canSetAccidental(key.alter))
        }
    }
}

/// Compact width: whole to sixteenth, dot, rest.
struct DurationPalette: View {
    let model: EditorModel

    var body: some View {
        Palette {
            DurationKeys(model: model)
            PaletteSeparator()
            DotKey(model: model)
            RestKey(model: model)
        }
    }
}

/// Compact width: sharp, flat, natural, tie, hand, add, delete.
struct ToolPalette: View {
    let model: EditorModel

    var body: some View {
        let note = model.selected
        Palette {
            AccidentalKeys(model: model)
            PaletteSeparator()
            TieKey(model: model)
            PaletteKey(
                symbol: .label(note?.hand == .left ? String(localized: "LH") : String(localized: "RH")),
                name: note?.hand == .left ? "Left hand. Move to the right hand" : "Right hand. Move to the left hand"
            ) {
                model.setHand(note?.hand == .left ? .right : .left)
            }
            .disabled(note == nil)
            PaletteKey(symbol: .icon("plus"), name: "Add notes", on: model.mode == .add) {
                model.mode = model.mode == .add ? .select : .add
            }
            PaletteSeparator()
            // With a note selected it deletes the note; otherwise it turns erasing on and off.
            PaletteKey(
                symbol: .icon("trash"), name: note == nil ? "Erase notes" : "Delete note", on: model.mode == .erase, color: .lingon
            ) {
                if let note {
                    model.remove(note.id)
                } else {
                    model.mode = model.mode == .erase ? .select : .erase
                }
            }
        }
    }
}

// MARK: Inspector

/// The pitch stepper: a Paper capsule with a semitone down and a semitone up. One adjustable element for VoiceOver.
struct PitchStepper: View {
    let model: EditorModel
    var height: CGFloat = Size.touchTarget

    var body: some View {
        HStack(spacing: 0) {
            half("chevron.down", -1)
            Rectangle().fill(.ink.opacity(0.14)).frame(width: 0.5, height: height)
            half("chevron.up", 1)
        }
        .background(.paper, in: .capsule)
        .overlay { Capsule().strokeBorder(.hairline, lineWidth: 0.5) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Pitch")
        .accessibilityValue(model.pitchName ?? "")
        .accessibilityAdjustableAction { model.nudge($0 == .increment ? 1 : -1) }
    }

    private func half(_ systemName: String, _ semitones: Int) -> some View {
        Button {
            model.nudge(semitones)
        } label: {
            // Drawn `height` high, 44 pt to touch.
            Image(systemName: systemName)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(.ink)
                .frame(width: Size.touchTarget, height: Size.touchTarget)
                .contentShape(.rect)
                .padding(.vertical, (height - Size.touchTarget) / 2)
        }
        .buttonStyle(.plain)
        .buttonRepeatBehavior(.enabled)
    }
}

/// What the inspector says when no note is selected.
private func hint(_ mode: EditorModel.Mode) -> (title: String, detail: String) {
    switch mode {
    case .select: (String(localized: "No note"), String(localized: "Tap a note to select it"))
    case .add: (String(localized: "Add"), String(localized: "Tap the staff or a key"))
    case .erase: (String(localized: "Erase"), String(localized: "Tap a note to remove it"))
    }
}

/// The pitch name with where the dragged note came from: "G5 from E5".
private struct PitchTitle: View {
    let model: EditorModel
    let size: CGFloat
    @ScaledMetric(relativeTo: .title) private var scale: CGFloat = 1
    @ScaledMetric(relativeTo: .body) private var fromSize: CGFloat = 17

    var body: some View {
        let name = model.pitchName ?? hint(model.mode).title
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(name)
                .font(.system(size: size * scale, weight: .semibold, design: .serif))
                .foregroundStyle(model.drag == nil ? Color.ink : Color.fjord)
            if let drag = model.drag, drag.pitch != model.selected?.pitch {
                Text("from \(Piece.pitchName(drag.pitch, fifths: model.piece.fifths, spelling: nil))")
                    .font(.system(size: fromSize))
                    .foregroundStyle(.stone)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .frame(minHeight: (size + 4) * scale, alignment: .leading)
    }
}

/// Compact width: the pitch name, a line about the note, and the stepper.
struct NoteInspector: View {
    let model: EditorModel

    var body: some View {
        HStack(spacing: Spacing.s12) {
            VStack(alignment: .leading, spacing: 0) {
                PitchTitle(model: model, size: 30)
                Text(model.dragDescription
                    ?? model.selected.map { model.description(of: $0, withBar: false) }
                    ?? hint(model.mode).detail)
                    .textStyle(.footnote)
                    .monospacedDigit()
                    // The hint is guidance, not metadata: Slate.
                    .foregroundStyle(model.selected == nil ? Color.slate : Color.stone)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            if model.selected != nil, model.drag == nil {
                PitchStepper(model: model)
            }
        }
        .frame(minHeight: 52)
    }
}

/// Regular width: the trailing column with the note, its length, accidental and hand, and Delete.
struct InspectorColumn: View {
    let model: EditorModel

    var body: some View {
        let note = model.selected
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Eyebrow("Note")
                HStack {
                    PitchTitle(model: model, size: 40)
                    Spacer(minLength: Spacing.s8)
                    if note != nil, model.drag == nil { PitchStepper(model: model, height: 40) }
                }
                .padding(.top, 6)
                Text(model.dragDescription ?? note.map { model.description(of: $0, withBar: true) } ?? hint(model.mode).detail)
                    .textStyle(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(note == nil ? Color.slate : Color.stone)
                    .padding(.top, 2)

                Group {
                    Eyebrow("Length").padding(.top, 26)
                    Palette { DurationKeys(model: model) }.padding(.top, Spacing.s8)
                    Palette {
                        DotKey(model: model)
                        RestKey(model: model)
                        TieKey(model: model)
                    }
                    .padding(.top, Spacing.s8)

                    Eyebrow("Accidental").padding(.top, 26)
                    Palette { AccidentalKeys(model: model) }.padding(.top, Spacing.s8)

                    Eyebrow("Hand").padding(.top, 26)
                    HandSwitch(hand: note?.hand) { model.setHand($0) }
                        .disabled(note == nil)
                        .padding(.top, Spacing.s8)

                    Button {
                        if let note { model.remove(note.id) }
                    } label: {
                        HStack(spacing: Spacing.s8) {
                            Image(systemName: "trash").font(.system(size: 17, weight: .medium))
                            Text("Delete note").textStyle(.headline)
                        }
                        .foregroundStyle(.lingon)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(.lingonWash, in: .capsule)
                        .contentShape(.capsule)
                    }
                    .buttonStyle(.plain)
                    .disabled(note == nil)
                    .opacity(note == nil ? 0.5 : 1)
                    .padding(.top, 28)
                }
                .opacity(model.drag == nil ? 1 : 0.3)
            }
            .padding(.horizontal, Spacing.s20)
            .padding(.top, 18)
            .padding(.bottom, Spacing.s20)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(width: 300)
        .background(Color.snow.ignoresSafeArea())
        .overlay(alignment: .leading) { EditorHairline(vertical: true).ignoresSafeArea() }
    }
}

/// Left or right hand: two segments on Paper with radius 14, the chosen one Ink.
private struct HandSwitch: View {
    let hand: Hand?
    let choose: (Hand) -> Void
    @ScaledMetric(relativeTo: .subheadline) private var textSize: CGFloat = 14

    var body: some View {
        HStack(spacing: 0) {
            ForEach([Hand.left, .right], id: \.self) { side in
                let chosen = side == hand
                Button {
                    choose(side)
                } label: {
                    // Drawn 36 pt high, 44 pt to touch.
                    Text(side == .left ? "Left" : "Right")
                        .font(.system(size: textSize, weight: chosen ? .semibold : .medium))
                        .foregroundStyle(chosen ? Color.white : Color.slate)
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .background(chosen ? Color.ink : .clear, in: .rect(cornerRadius: 10, style: .continuous))
                        .frame(minHeight: Size.touchTarget)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(side == .left ? "Left hand" : "Right hand")
                .accessibilityAddTraits(chosen ? .isSelected : [])
            }
        }
        .padding(.horizontal, 4)
        .background(.paper, in: .rect(cornerRadius: 14, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.hairline, lineWidth: 0.5) }
    }
}
