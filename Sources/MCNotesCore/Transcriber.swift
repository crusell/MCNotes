import Foundation

/// The whole pipeline, shared by the command-line tool and the app.
public enum Transcriber {
    /// Samples (22050 Hz mono) to notes. With `filter`, background sound is removed first.
    public static func notes(samples: [Float], filter: Bool = true) throws -> [Note] {
        try listen(samples: samples, filter: filter) { _, _ in }.notes
    }

    /// Reads an audio file and finds the notes in it. `progress` gets a fraction 0...1 and the current stage.
    /// Throws `CancellationError` when the surrounding task is cancelled
    /// (checked between stages, stretches of the noise filter and model windows).
    public static func transcribe(
        file: URL, filter: Bool, progress: @Sendable (Double, TranscriptionStage) -> Void
    ) throws -> Transcription {
        progress(0, .loading)
        let samples = try AudioLoader.load(file)
        try Task.checkCancellation()
        let (notes, activations) = try listen(samples: samples, filter: filter) { progress(0.05 + 0.95 * $0, $1) }
        return Transcription(
            notes: notes,
            activations: NoteActivations(
                framesPerSecond: BasicPitch.framesPerSecond, frameCount: activations.frameCount, values: activations.notes),
            duration: Double(samples.count) / BasicPitch.sampleRate)
    }

    private static func listen(
        samples: [Float], filter: Bool, progress: (Double, TranscriptionStage) -> Void
    ) throws -> (notes: [Note], activations: Activations) {
        // The model takes most of the time.
        let listenStart = filter ? 0.2 : 0
        if filter { progress(0, .cleaning) }
        let audio = filter ? try NoiseFilter.removeSteadyNoise(samples) { progress(listenStart * $0, .cleaning) } : samples
        try Task.checkCancellation()
        progress(listenStart, .listening)
        let activations = try BasicPitch.run(samples: audio) { progress(listenStart + (0.95 - listenStart) * $0, .listening) }
        progress(0.95, .writing)
        let levels = KeyLevels(audio)
        let played = NoteCleanup.played(NoteDecoder.heard(activations), levels: levels)
        let struck = filter ? NoiseFilter.removeFaintNotes(try NoiseFilter.removeUnstruckNotes(played, samples: audio), samples: audio) : played
        let kept = NoteCleanup.sustained(struck, levels: levels)
        try Task.checkCancellation()
        progress(1, .writing)
        return (kept, activations)
    }

    /// Quantizes notes at the settings' tempo and grid, assigns hands around the split pitch, lets notes last
    /// until the next one in their hand, and detects the key when the settings do not name one.
    public static func piece(from notes: [Note], settings: TranscriptionSettings, title: String) -> Piece {
        let beats = settings.beatsToFollow
        let quantized = beats.map {
            Quantizer.quantize(
                notes, track: $0.track, unitsPerBeat: $0.unitsPerBeat, grid: settings.shortestNote,
                unitsPerBar: settings.time.unitsPerBar, bass: settings.splitPitch)
        } ?? Quantizer.quantize(notes, bpm: settings.bpm, grid: settings.shortestNote)
        let splits = Hands.splits(quantized, home: settings.splitPitch)
        var pieceNotes = quantized.map {
            PieceNote(pitch: $0.pitch, start: $0.start, duration: $0.duration, hand: $0.pitch >= splits[$0.start]! ? .right : .left)
        }
        // A key is usually released a little before the next one goes down. Write that as a note that
        // lasts until the next one in the same hand, when the silence is at most an eighth and no longer
        // than the note itself. Longer silences stay rests, so staccato stays short.
        for hand in [Hand.left, .right] {
            let starts = Set(pieceNotes.filter { $0.hand == hand }.map(\.start)).sorted()
            for index in pieceNotes.indices where pieceNotes[index].hand == hand {
                let note = pieceNotes[index]
                guard let next = starts.first(where: { $0 > note.start }) else { continue }
                let gap = next - (note.start + note.duration)
                if gap > 0, gap <= min(note.duration, 2) { pieceNotes[index].duration = next - note.start }
            }
        }
        return Piece(
            title: title, bpm: beats.map { $0.track.quarterBPM(unitsPerBeat: $0.unitsPerBeat).rounded() } ?? settings.bpm,
            time: settings.time,
            fifths: settings.fifths ?? Piece.detectKey(pieceNotes), notes: pieceNotes)
    }

    /// Writes `<base>.mid` (timing as played) and `<base>.musicxml` (quantized at `bpm`).
    public static func writeFiles(notes: [Note], bpm: Double, base: URL) throws -> (midi: URL, score: URL) {
        let midi = base.appendingPathExtension("mid")
        let score = base.appendingPathExtension("musicxml")
        try MIDIWriter.data(notes: notes, bpm: bpm).write(to: midi)
        try MusicXML.string(notes: Quantizer.quantize(notes, bpm: bpm), bpm: bpm)
            .write(to: score, atomically: true, encoding: .utf8)
        return (midi, score)
    }
}
