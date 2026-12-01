import Foundation

/// Gives the messages in a random order.
/// Each message comes one time before any message comes again.
struct ShuffleQueue {
    private var queue: [UUID] = []
    private var last: UUID?

    /// Returns the next ID. `ids` contains the IDs of the messages that the app can show now.
    /// The queue removes the IDs that are not in `ids`. New IDs join at the start of the next round.
    mutating func next(from ids: [UUID]) -> UUID? {
        let usable = Set(ids)
        queue.removeAll { !usable.contains($0) }
        if queue.isEmpty {
            queue = ids.shuffled()
            // Do not show the same message two times in a row at the start of a new round.
            if queue.count > 1, queue.first == last {
                queue.swapAt(0, Int.random(in: 1..<queue.count))
            }
        }
        guard !queue.isEmpty else { return nil }
        let id = queue.removeFirst()
        last = id
        return id
    }
}
