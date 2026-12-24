import MCNotesCore
import SwiftUI

/// Export and share (design section 08). Present it with `.sheet`.
/// Shows the first page that would be sent, one format at a time, then the system share sheet.
struct ShareView: View {
    let entryID: UUID
    /// The presenter is in regular width, where the sheet is a form sheet.
    var regularWidth = false

    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var format = ExportFormat.pdf
    @State private var firstPage: UIImage?
    @State private var pageCount = 1
    @ScaledMetric(relativeTo: .footnote) private var closeSize: CGFloat = 13

    private static let previewSize = CGSize(width: 170, height: 240)

    var body: some View {
        if let entry = library.entry(entryID), let piece = entry.piece {
            ScrollView {
                VStack(spacing: 0) {
                    page
                    Text("A4 · \(pageCount == 1 ? "1 page" : "\(pageCount) pages")")
                        .textStyle(.footnote)
                        .monospacedDigit()
                        .foregroundStyle(.stone)
                        .padding(.top, Spacing.s12)
                    Card {
                        VStack(spacing: 0) {
                            ForEach(ExportFormat.allCases) { choice in
                                if choice != ExportFormat.allCases.first { RowSeparator() }
                                row(choice, duration: entry.duration)
                            }
                        }
                    }
                    .padding(.top, Spacing.s16)
                }
                .padding(.horizontal, Spacing.cardMargin)
                .padding(.top, 10)
                .padding(.bottom, Spacing.s24)
            }
            .scrollBounceBehavior(.basedOnSize)
            .safeAreaInset(edge: .top, spacing: 0) { header }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                ShareLink(
                    item: ScoreExport(format: format, piece: piece, recording: entry.recording),
                    preview: SharePreview(entry.title)
                ) {
                    HStack(spacing: Spacing.s8) {
                        Image(systemName: "square.and.arrow.up").font(.system(size: 17, weight: .semibold))
                        Text(format.shareTitle).textStyle(.headline)
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: Size.primaryButton)
                    .background(.ink, in: .capsule)
                    .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .padding(.horizontal, Spacing.cardMargin)
                .padding(.vertical, Spacing.s8)
                .background(.snow)
            }
            .background(.snow)
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
            .presentationCornerRadius(regularWidth ? Radius.sheetRegular : Radius.sheet)
            .presentationSizing(.form)
            .task(id: piece) {
                // Laid out and drawn off the main actor: a long piece must not stall the sheet.
                let width = Self.previewSize.width
                let (count, image) = await Task.detached(priority: .userInitiated) {
                    let pdf = ScorePDF(piece: piece)
                    return (pdf.pageCount, pdf.image(page: 0, width: width))
                }.value
                guard !Task.isCancelled else { return }
                pageCount = count
                firstPage = image
            }
        }
    }

    /// The first page of the PDF. The page lifts off the sheet, as in the mockup.
    private var page: some View {
        Rectangle()
            .fill(.paper)
            .frame(width: Self.previewSize.width, height: Self.previewSize.height)
            .overlay {
                if let firstPage { Image(uiImage: firstPage).resizable() }
            }
            .clipShape(.rect(cornerRadius: 4))
            .overlay { RoundedRectangle(cornerRadius: 4).strokeBorder(.ink.opacity(0.1), lineWidth: 0.5) }
            .shadow(color: .ink.opacity(0.25), radius: 15, y: 14)
            .padding(.bottom, Spacing.s4)
            .accessibilityElement()
            .accessibilityLabel("First page of the sheet music")
    }

    private var header: some View {
        HStack {
            Text("Share").textStyle(.title).foregroundStyle(.ink).accessibilityAddTraits(.isHeader)
            Spacer()
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: closeSize, weight: .bold))
                    .foregroundStyle(.ink)
                    .frame(width: 36, height: 36)
                    .background(.fog, in: .circle)
                    .frame(width: Size.touchTarget, height: Size.touchTarget)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .padding(-4)
            .accessibilityLabel("Close")
        }
        .padding(EdgeInsets(top: 14, leading: 20, bottom: 6, trailing: 16))
        .background(.snow)
    }

    /// Icon tile, name, purpose, radio.
    private func row(_ choice: ExportFormat, duration: Double) -> some View {
        let isOn = choice == format
        return Button {
            format = choice
        } label: {
            HStack(spacing: Spacing.s12) {
                Image(systemName: choice.systemImage)
                    .font(.system(size: 18, weight: .regular))
                    .foregroundStyle(.ink)
                    .frame(width: 40, height: 40)
                    .background(.fog, in: .rect(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    Text(choice.title).textStyle(.headline).foregroundStyle(.ink)
                    Text(choice.purpose(duration: duration))
                        .textStyle(.footnote)
                        .monospacedDigit()
                        .foregroundStyle(.stone)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                ZStack {
                    if isOn {
                        Circle().fill(.fjord)
                        Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                    } else {
                        Circle().strokeBorder(.mist, lineWidth: 1.5)
                    }
                }
                .frame(width: 24, height: 24)
            }
            .padding(.horizontal, Spacing.s16)
            .padding(.vertical, 10)
            .frame(minHeight: 56)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

#if DEBUG
#Preview("Share") {
    let library = Library(folder: .temporaryDirectory.appending(path: "preview-share-\(UUID().uuidString)"))
    let take = library.newRecordingURL()
    library.add(recording: take.id, duration: 27)
    library.save(.preview, for: take.id)
    return Color.paper
        .sheet(isPresented: .constant(true)) { ShareView(entryID: take.id) }
        .environment(library)
}
#endif
