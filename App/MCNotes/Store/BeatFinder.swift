import AVFoundation
import MCNotesCore
#if canImport(MusicUnderstanding)
import MusicUnderstanding
#endif

enum BeatFinder {
    /// The system can measure beats.
    static var isAvailable: Bool {
        #if canImport(MusicUnderstanding)
        if #available(iOS 27, *) { return true }
        #endif
        return false
    }

    /// Where the beats of a recording are, measured by the system. Nil before iOS 27, and for a take
    /// in which no beat is found.
    static func beats(in file: URL) async -> BeatTrack? {
        #if canImport(MusicUnderstanding)
        guard #available(iOS 27, *) else { return nil }
        let times: [Double], bars: [Double]
        do {
            let session = try await MusicUnderstandingSession(asset: AVURLAsset(url: file))
            guard let rhythm = try await session.analyze(for: [.rhythm]).rhythm else { return nil }
            times = rhythm.beats.map(\.seconds)
            bars = rhythm.bars.map(\.seconds)
        } catch { return nil }
        // What the core needs: times that only go forward.
        var beats: [Double] = []
        for time in times where time.isFinite && time > (beats.last ?? -.infinity) { beats.append(time) }
        guard beats.count > 1 else { return nil }
        return BeatTrack(beats: beats, bars: bars.filter(\.isFinite))
        #else
        return nil
        #endif
    }
}
