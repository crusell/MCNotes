import AVFoundation
import MCNotesCore
import Observation

/// One recording and what was written from it.
struct LibraryEntry: Identifiable, Equatable {
    let id: UUID
    var title: String
    var created: Date
    var duration: Double  // seconds
    var recording: URL
    var piece: Piece?  // nil until transcribed
    var settings: TranscriptionSettings
}

/// The notes the model heard in a recording, kept so that notation settings can change without listening again.
struct HeardNotes: Codable, Sendable {
    /// The noise filter setting they were heard with. Nil: the keys of a connected piano, exact whatever it is set to.
    var filter: Bool?
    var notes: [Note]
    var duration: Double  // seconds of audio
    /// Which way of listening heard them. Nil: the first one. Notes from an older one are heard again.
    var listening: Int? = HeardNotes.currentListening

    /// 2: clear strikes kept, held notes joined, lengths from the sound (December 2026).
    static let currentListening = 2

    /// Whether these notes are what listening with this noise filter would give now.
    /// `filter` nil: the notes from the keys.
    func fits(filter: Bool?) -> Bool {
        self.filter == filter && (filter == nil || listening == Self.currentListening)
    }
}

enum ImportError: LocalizedError {
    case noSound

    var errorDescription: String? { String(localized: "There is no sound in this file that MCNotes can read.") }
}

/// The pieces on disk. Each entry is a folder in Documents named by its id, with
/// `recording.m4a`, `meta.json`, `piece.json` (once transcribed) and the cache of what was heard:
/// `heard.json` (the notes) and `activations.plist` (the model's activations, as bytes).
@MainActor
@Observable
final class Library {
    /// Newest first.
    private(set) var entries: [LibraryEntry] = []
    /// Set when a file could not be read or written. The root view shows it and sets it back to nil.
    var errorMessage: String?
    /// The transcriptions that are running. One outlives its screen, and is not started twice.
    @ObservationIgnored var runs: [UUID: TranscriptionRun] = [:]

    @ObservationIgnored private let root: URL
    @ObservationIgnored private let files = FileManager.default
    /// Entries whose `piece.json` could not be read. The file is set aside, not overwritten, by the next score.
    @ObservationIgnored private var unreadableScores: Set<UUID> = []

    private struct Meta: Codable {
        var title: String
        var created: Date
        var duration: Double
        var settings: TranscriptionSettings
    }

    private enum FileName {
        static let recording = "recording.m4a"
        static let meta = "meta.json"
        static let piece = "piece.json"
        static let unreadablePiece = "piece-unreadable.json"
        static let heard = "heard.json"
        static let keys = "keys.json"
        static let activations = "activations.plist"
    }

    private enum Loaded<Value> {
        case value(Value), missing
        /// The file is there but cannot be read or understood.
        case damaged
    }

    init(folder: URL = .documentsDirectory) {
        root = folder
        importLooseRecordings()
        entries = folders().compactMap(readEntry).sorted { $0.created > $1.created }
    }

    /// The run that writes an entry down: the one that is going, or a new one.
    /// `settings`: nil = the entry's own. They do not change a run that is going.
    func transcription(of id: UUID, settings: TranscriptionSettings?, animated: Bool) -> TranscriptionRun? {
        if let run = runs[id] { return run }
        guard let entry = entry(id) else { return nil }
        let run = TranscriptionRun(entry: entry, settings: settings ?? entry.settings, library: self, animated: animated)
        runs[id] = run
        return run
    }

    func entry(_ id: UUID) -> LibraryEntry? {
        entries.first { $0.id == id }
    }

    /// A new entry folder and the file to record into. The entry exists once `add(recording:duration:)` is called;
    /// call `delete` instead when the recording is abandoned.
    func newRecordingURL() -> (id: UUID, url: URL) {
        let id = UUID()
        attempt { try files.createDirectory(at: folder(id), withIntermediateDirectories: true) }
        return (id, folder(id).appending(path: FileName.recording))
    }

    /// Makes the entry for a finished recording. The title is the date and time.
    func add(recording id: UUID, duration: Double, title: String? = nil, settings: TranscriptionSettings = TranscriptionSettings()) {
        let created = Date()
        let entry = LibraryEntry(
            id: id, title: title ?? Self.defaultTitle(created), created: created, duration: duration,
            recording: folder(id).appending(path: FileName.recording), piece: nil, settings: settings)
        entries.insert(entry, at: 0)
        writeMeta(entry)
    }

    /// Makes an entry from a sound file or a film: its sound becomes the recording. Without a title it gets
    /// the date and time. Nil, with the reason in `errorMessage`, when the file has no sound that can be read.
    func add(file: URL, title: String?) async -> UUID? {
        let (id, recording) = newRecordingURL()
        do {
            let asset = AVURLAsset(url: file)
            guard try await !asset.loadTracks(withMediaType: .audio).isEmpty,
                let export = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A)
            else { throw ImportError.noSound }
            try await export.export(to: recording, as: .m4a)
            let duration = try await asset.load(.duration).seconds
            add(recording: id, duration: duration, title: title)
            return id
        } catch {
            try? files.removeItem(at: folder(id))
            errorMessage = error.localizedDescription
            return nil
        }
    }

    /// Stores the piece, also on disk, and the settings the piece was written with when they are given.
    /// The title is the entry's: the piece takes it, so a rename made while the piece was being
    /// written or edited stays. Only `rename` changes the title.
    func save(_ piece: Piece, settings: TranscriptionSettings? = nil, for id: UUID) {
        update(id) {
            $0.piece = piece
            $0.piece?.title = $0.title
            if let settings { $0.settings = settings }
        }
    }

    /// The settings the next transcription of this entry uses.
    func saveSettings(_ settings: TranscriptionSettings, for id: UUID) {
        update(id) { $0.settings = settings }
    }

    func rename(_ id: UUID, to title: String) {
        update(id) {
            $0.title = title
            $0.piece?.title = title
        }
    }

    /// Removes the entry and its files. Also for a recording that never became an entry.
    func delete(_ id: UUID) {
        entries.removeAll { $0.id == id }
        try? files.removeItem(at: folder(id))
    }

    // MARK: What was heard

    /// Caches what the model heard: the notes and the activations. The files are written off the main actor.
    func saveTranscription(_ transcription: MCNotesCore.Transcription, filter: Bool?, for id: UUID) async {
        let folder = folder(id)
        let problem = await Task.detached(priority: .utility) { () -> String? in
            do {
                // The activations first: where there are notes, there are activations.
                let plist = PropertyListEncoder()
                plist.outputFormat = .binary
                try plist.encode(transcription.activations)
                    .write(to: folder.appending(path: FileName.activations), options: .atomic)
                let heard = HeardNotes(filter: filter, notes: transcription.notes, duration: transcription.duration)
                try JSONEncoder().encode(heard).write(to: folder.appending(path: FileName.heard), options: .atomic)
                return nil
            } catch {
                return error.localizedDescription
            }
        }.value
        if let problem { errorMessage = problem }
    }

    /// Keeps the notes a connected piano sent while it was recorded, and makes them what was heard.
    func saveKeys(_ notes: [Note], duration: Double, for id: UUID) async {
        let keys = HeardNotes(filter: nil, notes: notes, duration: duration)
        attempt { try JSONEncoder().encode(keys).write(to: folder(id).appending(path: FileName.keys), options: .atomic) }
        await useKeys(keys, for: id)
    }

    /// Makes the notes from the keys what was heard, in place of what the model hears.
    func useKeys(_ keys: HeardNotes, for id: UUID) async {
        let played = MCNotesCore.Transcription(
            notes: keys.notes, activations: NoteActivations(notes: keys.notes, duration: keys.duration), duration: keys.duration)
        await saveTranscription(played, filter: nil, for: id)
    }

    /// Whether a piano's keys were recorded with this take.
    func hasKeys(_ id: UUID) -> Bool {
        files.fileExists(atPath: folder(id).appending(path: FileName.keys).path)
    }

    /// The notes from the keys of a connected piano. Nil for a take without them.
    func keys(for id: UUID) async -> HeardNotes? {
        let file = folder(id).appending(path: FileName.keys)
        let kept = await Task.detached(priority: .userInitiated) {
            if case .value(let keys) = Self.load(HeardNotes.self, from: file) { keys } else { HeardNotes?.none }
        }.value
        if let kept { return kept }
        // A take from before the keys had a file of their own: they are what was heard.
        if let heard = await heardNotes(for: id), heard.filter == nil { return heard }
        return nil
    }

    /// The cached notes. Nil before the first transcription.
    func heardNotes(for id: UUID) async -> HeardNotes? {
        let file = folder(id).appending(path: FileName.heard)
        return await Task.detached(priority: .userInitiated) {
            if case .value(let heard) = Self.load(HeardNotes.self, from: file) { heard } else { nil }
        }.value
    }

    /// The cached activations of the model, for Compare. Nil before the first transcription.
    func activations(for id: UUID) async -> NoteActivations? {
        let file = folder(id).appending(path: FileName.activations)
        return await Task.detached(priority: .userInitiated) {
            (try? Data(contentsOf: file)).flatMap { try? PropertyListDecoder().decode(NoteActivations.self, from: $0) }
        }.value
    }

    /// "24 December, 16:12"
    static func defaultTitle(_ date: Date) -> String {
        date.formatted(.dateTime.day().month(.wide)) + ", " + date.formatted(.dateTime.hour().minute())
    }

    // MARK: Files

    private func folder(_ id: UUID) -> URL {
        root.appending(path: id.uuidString, directoryHint: .isDirectory)
    }

    private func folders() -> [URL] {
        (try? files.contentsOfDirectory(at: root, includingPropertiesForKeys: [.creationDateKey])) ?? []
    }

    private func readEntry(_ folder: URL) -> LibraryEntry? {
        guard let id = UUID(uuidString: folder.lastPathComponent) else { return nil }
        let recording = folder.appending(path: FileName.recording)
        let meta: Meta
        switch Self.load(Meta.self, from: folder.appending(path: FileName.meta)) {
        case .value(let read):
            meta = read
        case .missing:
            // A take that never became an entry: the app was closed while it recorded.
            // The unfinished audio file cannot be read.
            try? files.removeItem(at: folder)
            return nil
        case .damaged:
            // The recording is kept and listed. The file stays as it is until the entry is changed.
            let created = (try? folder.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? Date()
            meta = Meta(
                title: Self.defaultTitle(created), created: created, duration: Self.duration(of: recording),
                settings: TranscriptionSettings())
            errorMessage = String(localized: "The details of a recording could not be read. It is listed with a new title.")
        }
        var piece: Piece?
        switch Self.load(Piece.self, from: folder.appending(path: FileName.piece)) {
        case .value(let read):
            piece = read
        case .missing:
            break
        case .damaged:
            unreadableScores.insert(id)
            errorMessage = String(localized: "The score of \u{201C}\(meta.title)\u{201D} could not be read.")
        }
        return LibraryEntry(
            id: id, title: meta.title, created: meta.created, duration: meta.duration,
            recording: recording, piece: piece, settings: meta.settings)
    }

    /// Recordings of the earlier test app lie directly in Documents. Each becomes an entry.
    private func importLooseRecordings() {
        for file in folders() where file.pathExtension == "m4a" {
            let created = (try? file.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? Date()
            let (id, url) = newRecordingURL()
            let moved = (try? files.moveItem(at: file, to: url)) != nil
            let meta = Meta(
                title: Self.defaultTitle(created), created: created, duration: Self.duration(of: url),
                settings: TranscriptionSettings())
            if !moved || !write(meta, FileName.meta, id) {
                // Left where it was, for the next launch.
                if moved { try? files.moveItem(at: url, to: file) }
                try? files.removeItem(at: folder(id))
            }
        }
    }

    private static func duration(of recording: URL) -> Double {
        (try? AVAudioFile(forReading: recording)).map { Double($0.length) / $0.fileFormat.sampleRate } ?? 0
    }

    private func update(_ id: UUID, _ change: (inout LibraryEntry) -> Void) {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
        let old = entries[index]
        change(&entries[index])
        let entry = entries[index]
        if (entry.title, entry.settings) != (old.title, old.settings) { writeMeta(entry) }
        if entry.piece != old.piece, let piece = entry.piece {
            if unreadableScores.remove(id) != nil {
                let aside = folder(id).appending(path: FileName.unreadablePiece)
                try? files.removeItem(at: aside)
                try? files.moveItem(at: folder(id).appending(path: FileName.piece), to: aside)
            }
            write(piece, FileName.piece, id)
        }
    }

    private func writeMeta(_ entry: LibraryEntry) {
        write(
            Meta(title: entry.title, created: entry.created, duration: entry.duration, settings: entry.settings),
            FileName.meta, entry.id)
    }

    @discardableResult
    private func write(_ value: some Encodable, _ name: String, _ id: UUID) -> Bool {
        do {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            try encoder.encode(value).write(to: folder(id).appending(path: name), options: .atomic)
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    private nonisolated static func load<Value: Decodable>(_ type: Value.Type, from file: URL) -> Loaded<Value> {
        guard FileManager.default.fileExists(atPath: file.path) else { return .missing }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let data = try? Data(contentsOf: file), let value = try? decoder.decode(type, from: data) else { return .damaged }
        return .value(value)
    }

    private func attempt(_ work: () throws -> Void) {
        do { try work() } catch { errorMessage = error.localizedDescription }
    }
}
