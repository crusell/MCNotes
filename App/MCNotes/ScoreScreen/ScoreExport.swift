import CoreTransferable
import MCNotesCore
import UIKit
import UniformTypeIdentifiers

/// What a piece can be shared as (design section 08).
enum ExportFormat: CaseIterable, Identifiable {
    case pdf, musicXML, midi, recording

    var id: Self { self }

    var title: String {
        switch self {
        case .pdf: String(localized: "Sheet music")
        case .musicXML: String(localized: "Editable score")
        case .midi: "MIDI"
        case .recording: String(localized: "Recording")
        }
    }

    /// What the format is for. The recording states its length.
    func purpose(duration: Double) -> String {
        switch self {
        case .pdf: String(localized: "PDF, ready to print")
        case .musicXML: String(localized: "MusicXML for MuseScore or Dorico")
        case .midi: String(localized: "For GarageBand, Logic and keyboards")
        case .recording: String(localized: "The original audio, M4A · \(duration.clockText)")
        }
    }

    var systemImage: String {
        switch self {
        case .pdf: "doc"
        case .musicXML: "music.note.list"
        case .midi: "pianokeys"
        case .recording: "waveform"
        }
    }

    /// The title of the share button.
    var shareTitle: String {
        switch self {
        case .pdf: String(localized: "Share PDF")
        case .musicXML: String(localized: "Share MusicXML")
        case .midi: String(localized: "Share MIDI")
        case .recording: String(localized: "Share recording")
        }
    }

    var fileExtension: String {
        switch self {
        case .pdf: "pdf"
        case .musicXML: "musicxml"
        case .midi: "mid"
        case .recording: "m4a"
        }
    }

    var contentType: UTType {
        switch self {
        case .pdf: .pdf
        case .musicXML: UTType(filenameExtension: "musicxml", conformingTo: .xml) ?? .xml
        case .midi: .midi
        case .recording: .mpeg4Audio
        }
    }
}

/// A piece in one format, for `ShareLink`. The file is written when the share sheet asks for it.
struct ScoreExport: Transferable, Sendable {
    let format: ExportFormat
    let piece: Piece
    let recording: URL

    static var transferRepresentation: some TransferRepresentation {
        file(.pdf)
        file(.musicXML)
        file(.midi)
        file(.recording)
    }

    private static func file(_ format: ExportFormat) -> some TransferRepresentation<ScoreExport> {
        FileRepresentation(exportedContentType: format.contentType) { SentTransferredFile(try $0.write()) }
            .exportingCondition { $0.format == format }
    }

    /// Writes the file, named by the title, into a folder of its own in the temporary directory.
    private func write() throws -> URL {
        let files = FileManager.default
        let folder = URL.temporaryDirectory.appending(path: "Share", directoryHint: .isDirectory)
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = piece.title.components(separatedBy: CharacterSet(charactersIn: "/:\\")).joined(separator: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let url = folder.appending(path: (name.isEmpty ? "Score" : name) + "." + format.fileExtension)
        switch format {
        case .pdf:
            try ScorePDF(piece: piece).data().write(to: url, options: .atomic)
        case .musicXML:
            try Data(piece.musicXML().utf8).write(to: url, options: .atomic)
        case .midi:
            try piece.midi().write(to: url, options: .atomic)
        case .recording:
            try? files.removeItem(at: url)
            try files.copyItem(at: recording, to: url)
        }
        return url
    }
}

/// A piece on A4 pages: the title, then every system, drawn from the same layout as the screen.
struct ScorePDF {
    /// A4 in points.
    static let pageSize = CGSize(width: 595, height: 842)
    private static let margin: CGFloat = 48
    private static let titleTop: CGFloat = 52
    private static let titleHeight: CGFloat = 30
    /// Where the first system starts on the first page.
    private static let firstSystemTop: CGFloat = 96

    let piece: Piece
    private let layout: ScoreLayout
    /// The systems on each page.
    private let pages: [Range<Int>]

    var pageCount: Int { pages.count }

    init(piece: Piece) {
        self.piece = piece
        let layout = ScoreLayout(
            piece: piece, width: Self.pageSize.width - 2 * Self.margin, barsPerSystem: 4,
            style: ScoreStyle(staffSpace: 5.5, showBarNumbers: true, showTempo: true))
        var pages: [Range<Int>] = []
        var first = 0
        var y = Self.firstSystemTop
        for (index, system) in layout.systems.enumerated() {
            if y + system.frame.height > Self.pageSize.height - Self.margin, index > first {
                pages.append(first..<index)
                first = index
                y = Self.margin
            }
            y += system.frame.height
        }
        pages.append(first..<layout.systems.count)
        self.layout = layout
        self.pages = pages
    }

    func data() -> Data {
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [kCGPDFContextTitle as String: piece.title, kCGPDFContextCreator as String: "MCNotes"]
        return UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: Self.pageSize), format: format).pdfData { context in
            for page in pages.indices {
                context.beginPage()
                draw(page: page, in: context.cgContext)
            }
        }
    }

    /// One page as an image of the given width, on white.
    func image(page: Int, width: CGFloat) -> UIImage {
        let scale = width / Self.pageSize.width
        let size = CGSize(width: width, height: (Self.pageSize.height * scale).rounded())
        return UIGraphicsImageRenderer(size: size).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            context.cgContext.scaleBy(x: scale, y: scale)
            draw(page: page, in: context.cgContext)
        }
    }

    /// Draws a page with its top left at the origin. `context` must be UIKit's current context.
    private func draw(page: Int, in context: CGContext) {
        guard pages.indices.contains(page) else { return }
        var y = Self.margin
        if page == 0 {
            let centred = NSMutableParagraphStyle()
            centred.alignment = .center
            centred.lineBreakMode = .byTruncatingTail
            let font = UIFont.systemFont(ofSize: 24, weight: .semibold)
            (piece.title as NSString).draw(
                in: CGRect(
                    x: Self.margin, y: Self.titleTop, width: Self.pageSize.width - 2 * Self.margin, height: Self.titleHeight),
                withAttributes: [
                    .font: font.fontDescriptor.withDesign(.serif).map { UIFont(descriptor: $0, size: 24) } ?? font,
                    .foregroundColor: UIColor(red: 0x16 / 255, green: 0x1B / 255, blue: 0x20 / 255, alpha: 1),
                    .paragraphStyle: centred,
                ])
            y = Self.firstSystemTop
        }
        for index in pages[page] {
            context.saveGState()
            context.translateBy(x: Self.margin, y: y)
            ScoreRenderer.draw(layout, system: index, in: context)
            context.restoreGState()
            y += layout.systems[index].frame.height
        }
    }
}
