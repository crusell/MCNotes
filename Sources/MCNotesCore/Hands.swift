import Foundation

/// Decides which hand plays which notes.
enum Hands {
    /// Semitones one hand spans comfortably: a ninth.
    static let reach = 14

    /// For every start time in `notes`, the lowest pitch the right hand plays there. The split stays at
    /// `home` unless notes struck together are too far apart for one hand; then it moves into their widest
    /// gap, and moves on slowly from there, as a hand does. So a left hand that plays chords above
    /// middle C keeps them, and the melody above stays alone in the right hand.
    static func splits(_ notes: [QuantizedNote], home: Int) -> [Int: Int] {
        let chords = Dictionary(grouping: notes, by: \.start).map { ($0.key, $0.value.map(\.pitch).sorted()) }
            .sorted { $0.0 < $1.0 }
        guard !chords.isEmpty else { return [:] }
        let candidates = Array((home - 24)...(home + 24))

        func cost(_ pitches: [Int], split: Int) -> Double {
            let left = pitches.filter { $0 < split }
            let right = pitches.filter { $0 >= split }
            func stretch(_ hand: [Int]) -> Double { Double(max(0, (hand.last ?? 0) - (hand.first ?? 0) - reach)) }
            var cost = 0.02 * Double(abs(split - home)) + stretch(left) + stretch(right)
            let excess = pitches.last! - pitches.first! - reach
            if let low = left.last, let high = right.first {
                if excess > 0 {
                    // Too wide for one hand: the split belongs in the widest gap, the more so the wider the chord.
                    cost -= Double(min(high - low, 12)) * min(1, Double(excess) / 6)
                } else if pitches.count > 2 {
                    // A chord within reach is rather played by one hand.
                    cost += 0.5
                }
            }
            return cost
        }

        // The cheapest path of splits through the chords; moving the split costs by the distance.
        var totals = candidates.map { cost(chords[0].1, split: $0) }
        var cameFrom: [[Int]] = []
        for chord in chords.dropFirst() {
            var next = [Double](repeating: 0, count: candidates.count)
            var from = [Int](repeating: 0, count: candidates.count)
            for index in candidates.indices {
                let best = candidates.indices.min {
                    totals[$0] + 0.3 * Double(abs($0 - index)) < totals[$1] + 0.3 * Double(abs($1 - index))
                }!
                from[index] = best
                next[index] = totals[best] + 0.3 * Double(abs(best - index)) + cost(chord.1, split: candidates[index])
            }
            totals = next
            cameFrom.append(from)
        }
        var index = totals.indices.min { totals[$0] < totals[$1] }!
        var result = [chords[chords.count - 1].0: candidates[index]]
        for step in stride(from: cameFrom.count - 1, through: 0, by: -1) {
            index = cameFrom[step][index]
            result[chords[step].0] = candidates[index]
        }
        return result
    }
}
