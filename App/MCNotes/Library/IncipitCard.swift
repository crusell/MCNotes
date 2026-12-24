import MCNotesCore
import SwiftUI

/// A library entry as its opening bars (design section 01): the first two bars on a single staff,
/// the title, key · metre · tempo · bars, and the duration. A recording that is not written down
/// yet shows its waveform and a Transcribe pill.
///
/// In the sidebar of regular width the rows are tighter and only the selected one is a card.
struct IncipitCard: View {
    let entry: LibraryEntry
    /// The width the card is given.
    let width: CGFloat
    var isSidebar = false
    var isSelected = false

    @State private var levels: [Float] = []

    private var padding: CGSize { isSidebar ? CGSize(width: 14, height: 12) : CGSize(width: 16, height: 14) }
    /// In the sidebar the waveform row is 40 pt, as in the mockup.
    private var artworkHeight: CGFloat { isSidebar ? (entry.piece == nil ? 40 : 42) : 46 }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: isSidebar ? 18 : Radius.card, style: .continuous)
        VStack(alignment: .leading, spacing: isSidebar ? 8 : 10) {
            artwork.frame(maxWidth: .infinity, minHeight: artworkHeight, alignment: .leading)
            HStack(spacing: Spacing.s8) {
                VStack(alignment: .leading, spacing: 0) {
                    if isSidebar {
                        Text(entry.title).textStyle(.callout).fontWeight(.semibold)
                    } else {
                        Text(entry.title).textStyle(.headline)
                    }
                    Text(details).textStyle(.footnote).monospacedDigit().foregroundStyle(.stone)
                }
                .lineLimit(1)
                .foregroundStyle(.ink)
                Spacer(minLength: 0)
                if entry.piece != nil {
                    Text(entry.duration.clockText).textStyle(.footnote).monospacedDigit().foregroundStyle(.stone)
                } else if !isSidebar {
                    Pill(String(localized: "Transcribe"))
                }
            }
        }
        .padding(.horizontal, padding.width)
        .padding(.vertical, padding.height)
        .background { if !isSidebar || isSelected { shape.fill(.paper) } }
        .overlay {
            if !isSidebar {
                shape.strokeBorder(.hairline, lineWidth: 0.5)
            } else if isSelected {
                shape.strokeBorder(.fjord, lineWidth: 1.5)
            }
        }
        .contentShape(shape)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityHint(entry.piece == nil ? "Writes the recording down" : "Opens the score")
    }

    @ViewBuilder private var artwork: some View {
        let inner = width - 2 * padding.width
        if let piece = entry.piece {
            if inner > 0 {
                Image(
                    uiImage: IncipitCache.shared.image(
                        for: entry.id, piece: piece, width: inner, staffSpace: isSidebar ? 4.6 : StaffSpace.incipit)
                )
                .accessibilityHidden(true)
            }
        } else {
            // The mockup's #B9C0C2: Stone at 60 % on Paper.
            WaveformView(levels: levels, color: .stone.opacity(0.6))
                .frame(height: isSidebar ? 32 : 38)
                .task { levels = await RecordingLevels.load(entry.recording) }
        }
    }

    private var details: String {
        guard let piece = entry.piece else { return String(localized: "\(entry.duration.clockText) · Not written down yet") }
        var parts = [KeyName.major(piece.fifths), piece.time.name, "♩ \(Int(piece.bpm.rounded()))"]
        if !isSidebar { parts.append(String(localized: "\(piece.barCount) bars")) }
        return parts.joined(separator: " · ")
    }

    /// The card for VoiceOver: "First Snow, G major, 4 4 time, 72 beats per minute, 8 bars, 27 seconds".
    private var spoken: String {
        let length = Duration.seconds(Int(entry.duration.rounded())).formatted(.units(width: .wide))
        guard let piece = entry.piece else { return String(localized: "\(entry.title), \(length), not written down yet") }
        return [
            entry.title, NoteWords.spoken(KeyName.major(piece.fifths)), NoteWords.spoken(piece.time),
            String(localized: "\(Int(piece.bpm.rounded())) beats per minute"), String(localized: "\(piece.barCount) bars"), length,
        ].joined(separator: ", ")
    }
}

/// The incipits as images: each is laid out and drawn once, and again when its piece or size changes.
@MainActor
final class IncipitCache {
    static let shared = IncipitCache()

    private final class Item {
        let piece: Piece
        let width: CGFloat
        let staffSpace: CGFloat
        let image: UIImage

        init(piece: Piece, width: CGFloat, staffSpace: CGFloat, image: UIImage) {
            self.piece = piece
            self.width = width
            self.staffSpace = staffSpace
            self.image = image
        }
    }

    private let items = NSCache<NSUUID, Item>()

    func image(for id: UUID, piece: Piece, width: CGFloat, staffSpace: CGFloat) -> UIImage {
        if let item = items.object(forKey: id as NSUUID), item.width == width, item.staffSpace == staffSpace,
            item.piece == piece
        {
            return item.image
        }
        let layout = ScoreLayout(
            piece: piece, width: width, barsPerSystem: 2,
            // The piece goes on after the incipit, unless these bars are all of it.
            style: ScoreStyle(staffSpace: staffSpace, singleStaff: true, showFinalBarline: piece.barCount <= 2),
            barRange: 0..<min(2, piece.barCount))
        let image = ScoreRenderer.image(layout)
        items.setObject(Item(piece: piece, width: width, staffSpace: staffSpace, image: image), forKey: id as NSUUID)
        return image
    }
}

#if DEBUG
#Preview("Incipit cards") {
    let library = Library(folder: .temporaryDirectory.appending(path: "preview-cards-\(UUID().uuidString)"))
    let written = library.newRecordingURL(), take = library.newRecordingURL()
    library.add(recording: written.id, duration: 27)
    library.save(.preview, for: written.id)
    library.add(recording: take.id, duration: 48)
    return VStack(spacing: 10) {
        ForEach(library.entries) { IncipitCard(entry: $0, width: 361) }
        ForEach(library.entries) { IncipitCard(entry: $0, width: 320, isSidebar: true, isSelected: $0.piece != nil) }
    }
    .frame(width: 361)
    .padding(Spacing.cardMargin)
    .background(.snow)
}
#endif
