import AVFoundation
import MCNotesCore
#if canImport(MusicUnderstanding)
import MusicUnderstanding
#endif

enum BeatFinder {
    /// Where the beats of a recording are, measured by the system. Nil before iOS 27, and for a take
    /// in which no beat is found.
    static func beats(in file: URL) async -> BeatTrack? {
        #if canImport(MusicUnderstanding)
        guard #available(iOS 27, *),
            let session = try? await MusicUnderstandingSession(asset: AVURLAsset(url: file)),
            let rhythm = try? await session.analyze(for: [.rhythm]).rhythm
        else { return nil }
        // What the core needs: times that only go forward.
        var beats: [Double] = []
        for time in rhythm.beats.map(\.seconds) where time.isFinite && time > (beats.last ?? -.infinity) { beats.append(time) }
        guard beats.count > 1 else { return nil }
        return BeatTrack(beats: beats, bars: rhythm.bars.map(\.seconds).filter(\.isFinite))
        #else
        return nil
        #endif
    }
}
