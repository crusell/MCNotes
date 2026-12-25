import Foundation

/// Decides which hand plays which notes.
enum Hands {
    /// Semitones one hand spans comfortably: a ninth.
    static let reach = 14

    /// For every start time in `notes`, the lowest pitch the right hand plays there. The split stays at
    /// `home` unless a hand would have to stretch too far; then it moves to where neither has to, and
    /// moves on slowly from there, as a hand does. So a left hand that plays chords above middle C keeps
    /// them, with its bass note, and the melody above stays alone in the right hand.
    static func splits(_ notes: [QuantizedNote], home: Int) -> [Int: Int] {
        let struck = Dictionary(grouping: notes, by: \.start)
        let chords = struck.map { ($0.key, $0.value.map(\.pitch).sorted()) }.sorted { $0.0 < $1.0 }
        guard !chords.isEmpty else { return [:] }
        // The melody note the right hand is at when each chord far below it is struck: the top note goes on
        // until a quarter after it ends, or until a new top note above it or at most a fifth under it.
        // A right hand at a melody note cannot also take a chord far below; a bass note rings on in the
        // pedal while its hand moves, so nothing like it holds for the left hand.
        var held = [Int?](repeating: nil, count: chords.count)
        var top: (pitch: Int, until: Int)?
        for (index, chord) in chords.enumerated() {
            let highest = chord.1.last!
            if let top, chord.0 < top.until, highest < top.pitch - 7 {
                held[index] = top.pitch
            } else {
                let length = struck[chord.0]!.first { $0.pitch == highest }!.duration
                top = (highest, chord.0 + length + 4)
            }
        }
        let candidates = Array((home - 24)...(home + 24))

        func cost(_ pitches: [Int], held: Int?, split: Int) -> Double {
            let left = pitches.filter { $0 < split }
            var right = pitches.filter { $0 >= split }
            let lowestRight = right.first
            let holding = held.map { $0 >= split } ?? false
            if holding { right.append(held!) }
            func stretch(_ hand: ArraySlice<Int>) -> Double { Double(max(0, (hand.last ?? 0) - (hand.first ?? 0) - reach)) }
            // A bass note an octave or more under the rest of its hand is struck first and held by the pedal.
            let bass = left.count > 1 && left[1] - left[0] >= 12
            // A held melody note cannot be let go.
            var cost = 0.02 * Double(abs(split - home)) + stretch(left.dropFirst(bass ? 1 : 0))
                + stretch(right[...]) * (holding ? 2 : 1)
            if left.last != nil, lowestRight != nil {
                // Notes that either hand could take go with the bass: the top is the melody.
                cost += 0.1 * Double(right.count - (holding ? 2 : 1))
                // A chord within reach is rather played by one hand.
                if pitches.count > 2, pitches.last! - pitches.first! <= reach { cost += 2 }
            }
            return cost
        }

        // The cheapest path of splits through the chords; moving the split costs by the distance.
        var totals = candidates.map { cost(chords[0].1, held: nil, split: $0) }
        var cameFrom: [[Int]] = []
        for (chord, held) in zip(chords, held).dropFirst() {
            var next = [Double](repeating: 0, count: candidates.count)
            var from = [Int](repeating: 0, count: candidates.count)
            for index in candidates.indices {
                let best = candidates.indices.min {
                    totals[$0] + 0.3 * Double(abs($0 - index)) < totals[$1] + 0.3 * Double(abs($1 - index))
                }!
                from[index] = best
                next[index] = totals[best] + 0.3 * Double(abs(best - index)) + cost(chord.1, held: held, split: candidates[index])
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
