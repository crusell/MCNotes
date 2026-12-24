import Foundation
import MCNotesCore

// Usage: mcnotes <audio file> [--bpm 120] [--out <folder>] [--no-filter]
var arguments = Array(CommandLine.arguments.dropFirst())
var bpm = 120.0
var outFolder: String?

func takeOption(_ name: String) -> String? {
    guard let index = arguments.firstIndex(of: name), index + 1 < arguments.count else { return nil }
    let value = arguments[index + 1]
    arguments.removeSubrange(index...(index + 1))
    return value
}

if let value = takeOption("--bpm") {
    guard let parsed = Double(value), parsed >= 20, parsed <= 400 else {
        FileHandle.standardError.write(Data("--bpm must be a number between 20 and 400\n".utf8))
        exit(2)
    }
    bpm = parsed
}
outFolder = takeOption("--out")
let filter = !arguments.contains("--no-filter")
arguments.removeAll { $0 == "--no-filter" }

guard arguments.count == 1 else {
    FileHandle.standardError.write(Data("Usage: mcnotes <audio file> [--bpm 120] [--out <folder>] [--no-filter]\n".utf8))
    exit(2)
}

do {
    let input = URL(fileURLWithPath: arguments[0])
    guard FileManager.default.fileExists(atPath: input.path) else {
        throw AudioError(description: "No such file: \(input.path)")
    }
    let folder = outFolder.map { URL(fileURLWithPath: $0) } ?? input.deletingLastPathComponent()
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let base = folder.appendingPathComponent(input.deletingPathExtension().lastPathComponent)

    let samples = try AudioLoader.load(input)
    let notes = try Transcriber.notes(samples: samples, filter: filter)
    let quantized = Quantizer.quantize(notes, bpm: bpm)

    let midi = base.appendingPathExtension("mid")
    let score = base.appendingPathExtension("musicxml")
    try MIDIWriter.data(notes: notes, bpm: bpm).write(to: midi)
    try MusicXML.string(notes: quantized, bpm: bpm).write(to: score, atomically: true, encoding: .utf8)

    print(String(format: "%.1f s of audio, %d notes, tempo %g, noise filter %@", Double(samples.count) / BasicPitch.sampleRate, notes.count, bpm, filter ? "on" : "off"))
    print("MIDI (played timing):  \(midi.path)")
    print("Score (quantized):     \(score.path)")
} catch {
    FileHandle.standardError.write(Data("Error: \(error)\n".utf8))
    exit(1)
}
