import MCNotesCore
import SwiftUI

/// What a transcription produced, plus the files to share.
struct Transcription {
    var notes: [Note]
    var filter: Bool
    var midiFile: URL
    var scoreFile: URL
    var duration: Double { notes.map(\.end).max() ?? 0 }
}

struct TakeView: View {
    let take: URL
    @AppStorage("bpm") private var bpm = 120.0
    @AppStorage("filter") private var filter = true
    @State private var result: Transcription?
    @State private var isWorking = false
    @State private var errorMessage: String?
    @State private var playback = Playback()

    var body: some View {
        Form {
            Section("Settings") {
                Stepper("Tempo: \(Int(bpm)) bpm", value: $bpm, in: 30...240, step: 2)
                Toggle("Noise filter", isOn: $filter)
                Button(isWorking ? "Transcribing…" : "Transcribe") { transcribe() }
                    .disabled(isWorking)
            }
            Section("Listen") {
                playButton("Recording", source: .recording) { try playback.play(recording: take) }
                if let result {
                    playButton("Transcribed notes", source: .notes) {
                        try playback.play(midiFile: result.midiFile, duration: result.duration)
                    }
                }
            }
            if let result {
                Section("\(result.notes.count) notes") {
                    ScrollView(.horizontal) { PianoRoll(notes: result.notes) }
                        .listRowInsets(EdgeInsets())
                }
                Section("Export") {
                    ShareLink("Score (MusicXML)", item: result.scoreFile)
                    ShareLink("MIDI", item: result.midiFile)
                }
            }
            if let errorMessage {
                Section { Text(errorMessage).foregroundStyle(.red) }
            }
        }
        .navigationTitle(take.deletingPathExtension().lastPathComponent)
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { playback.stop() }
    }

    private func playButton(_ title: String, source: Playback.Source, start: @escaping () throws -> Void) -> some View {
        Button {
            if playback.playing == source {
                playback.stop()
            } else {
                do { try start() } catch { errorMessage = error.localizedDescription }
            }
        } label: {
            Label(title, systemImage: playback.playing == source ? "stop.fill" : "play.fill")
        }
    }

    private func transcribe() {
        isWorking = true
        errorMessage = nil
        playback.stop()
        // Tempo only affects the written files, so the notes are reused unless the filter changed.
        let known = result?.filter == filter ? result?.notes : nil
        let (take, bpm, filter) = (take, bpm, filter)
        Task {
            do {
                result = try await Task.detached(priority: .userInitiated) {
                    try Self.transcription(of: take, bpm: bpm, filter: filter, known: known)
                }.value
            } catch {
                errorMessage = error.localizedDescription
            }
            isWorking = false
        }
    }

    private nonisolated static func transcription(of take: URL, bpm: Double, filter: Bool, known: [Note]?) throws -> Transcription {
        let notes = try known ?? Transcriber.notes(samples: try AudioLoader.load(take), filter: filter)
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(take.deletingPathExtension().lastPathComponent)
        let files = try Transcriber.writeFiles(notes: notes, bpm: bpm, base: base)
        return Transcription(notes: notes, filter: filter, midiFile: files.midi, scoreFile: files.score)
    }
}

/// Notes as bars: time runs left to right, pitch bottom to top.
struct PianoRoll: View {
    let notes: [Note]
    private let pointsPerSecond = 60.0
    private let rowHeight = 5.0

    var body: some View {
        let low = (notes.map(\.pitch).min() ?? 60) - 2
        let high = (notes.map(\.pitch).max() ?? 60) + 2
        let width = ((notes.map(\.end).max() ?? 0) + 0.5) * pointsPerSecond
        ZStack(alignment: .topLeading) {
            Path { path in  // a line at every C
                for pitch in low...high where pitch % 12 == 0 {
                    path.addRect(CGRect(x: 0, y: Double(high - pitch + 1) * rowHeight, width: width, height: 0.5))
                }
            }
            .fill(.secondary.opacity(0.4))
            Path { path in
                for note in notes {
                    path.addRect(CGRect(
                        x: note.start * pointsPerSecond, y: Double(high - note.pitch) * rowHeight,
                        width: max(2, (note.end - note.start) * pointsPerSecond - 1), height: rowHeight - 1))
                }
            }
            .fill(.tint)
        }
        .frame(width: width, height: Double(high - low + 1) * rowHeight)
        .padding(.vertical, 8)
    }
}
