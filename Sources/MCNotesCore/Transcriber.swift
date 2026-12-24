import Foundation

/// The whole pipeline, shared by the command-line tool and the app.
public enum Transcriber {
    /// Samples (22050 Hz mono) to notes. With `filter`, background sound is removed first.
    public static func notes(samples: [Float], filter: Bool = true) throws -> [Note] {
        let audio = filter ? NoiseFilter.removeSteadyNoise(samples) : samples
        let notes = NoteDecoder.decode(try BasicPitch.run(samples: audio))
        return filter ? NoiseFilter.removeUnstruckNotes(notes, samples: audio) : notes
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
