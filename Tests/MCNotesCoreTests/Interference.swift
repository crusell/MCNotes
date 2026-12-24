import Foundation

/// Synthetic background sounds at 22050 Hz, for mixing into a clean recording.
enum Interference {
    static let rate = 22050.0

    /// Mains hum (50 Hz and two overtones) plus broadband hiss, both constant for the whole clip.
    static func room(count: Int, level: Float) -> [Float] {
        var seed: UInt64 = 42
        return (0..<count).map { i in
            let t = Double(i) / rate
            let hum = sin(2 * .pi * 50 * t) + 0.5 * sin(2 * .pi * 100 * t) + 0.3 * sin(2 * .pi * 150 * t)
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            let hiss = Double(seed >> 33) / Double(1 << 30) - 1
            return level * Float(0.5 * hum + 0.5 * hiss)
        }
    }

    /// Bird song: steady whistles and rising chirps between 2.5 and 4 kHz.
    static func birds(count: Int, level: Float) -> [Float] {
        var out = [Float](repeating: 0, count: count)
        func add(at start: Double, duration: Double, from: Double, to: Double) {
            let length = Int(duration * rate)
            var phase = 0.0
            for i in 0..<length {
                let position = Double(i) / Double(length)
                phase += 2 * .pi * (from + (to - from) * position) / rate
                let index = Int(start * rate) + i
                if index < count { out[index] += level * Float(sin(phase) * sin(.pi * position)) }
            }
        }
        for start in stride(from: 0.05, to: Double(count) / rate, by: 1.3) {
            add(at: start, duration: 0.35, from: 3136, to: 3136)  // whistle on G7
            for chirp in 0..<4 { add(at: start + 0.5 + Double(chirp) * 0.12, duration: 0.09, from: 2500, to: 4000) }
        }
        return out
    }
}
