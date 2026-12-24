import CoreML
import Foundation

/// Model output: one row per frame (about 11.6 ms), one column per piano key (A0...C8).
public struct Activations {
    public let frameCount: Int
    public var notes: [Float]
    public var onsets: [Float]
}

/// Runs Spotify's Basic Pitch model (Apache 2.0). Constants and windowing follow
/// `basic_pitch/inference.py` in https://github.com/spotify/basic-pitch.
public enum BasicPitch {
    public static let sampleRate = 22050.0
    static let hop = 256
    static let windowSamples = 43844
    static let windowFrames = 172
    static let overlapFrames = 30
    static let pitchCount = 88

    public static func run(samples: [Float]) throws -> Activations {
        guard let url = Bundle.module.url(forResource: "nmp", withExtension: "mlmodelc") else {
            throw AudioError(description: "Basic Pitch model missing from bundle")
        }
        let model = try MLModel(contentsOf: url)
        let overlapSamples = overlapFrames * hop
        let hopSamples = windowSamples - overlapSamples
        let half = overlapFrames / 2
        let padded = [Float](repeating: 0, count: overlapSamples / 2) + samples

        var notes: [Float] = []
        var onsets: [Float] = []
        for start in stride(from: 0, to: padded.count, by: hopSamples) {
            var window = Array(padded[start..<min(start + windowSamples, padded.count)])
            window += [Float](repeating: 0, count: windowSamples - window.count)
            let input = MLMultiArray(MLShapedArray<Float>(scalars: window, shape: [1, windowSamples, 1]))
            let output = try model.prediction(from: MLDictionaryFeatureProvider(dictionary: ["input_2": input]))
            for (name, append) in [("Identity_1", { notes += $0 }), ("Identity_2", { onsets += $0 })] as [(String, (ArraySlice<Float>) -> Void)] {
                guard let array = output.featureValue(for: name)?.multiArrayValue else {
                    throw AudioError(description: "Model output \(name) missing")
                }
                let scalars = MLShapedArray<Float>(converting: array).scalars
                // Drop the half-overlap at both ends of every window.
                append(scalars[(half * pitchCount)..<((windowFrames - half) * pitchCount)])
            }
        }

        let framesPerWindow = windowFrames - overlapFrames
        let expected = Int(Double(samples.count) / Double(hopSamples) * Double(framesPerWindow))
        let frameCount = min(expected, notes.count / pitchCount)
        return Activations(
            frameCount: frameCount,
            notes: Array(notes.prefix(frameCount * pitchCount)),
            onsets: Array(onsets.prefix(frameCount * pitchCount))
        )
    }

    /// Port of `model_frames_to_time`.
    static func time(frame: Int) -> Double {
        let windowOffset = Double(hop) / sampleRate * (Double(windowFrames) - Double(windowSamples) / Double(hop)) + 0.0018
        return Double(frame * hop) / sampleRate - windowOffset * Double(frame / windowFrames)
    }
}
