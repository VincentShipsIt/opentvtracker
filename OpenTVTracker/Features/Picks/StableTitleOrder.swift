import Foundation

/// Keeps the Discovery Wall and swipe deck in the order the viewer first saw it.
///
/// `AppModel.rankedPicks` re-scores the whole pool every time anything changes, so a freshly
/// loaded page of a higher-rated show would land in the middle of the grid, and the hero could
/// swap while scrolling. Merging against the previous order makes paging append-only.
enum StableTitleOrder {
    /// Titles already shown keep their place (and drop out if they disappeared); titles that are
    /// new appear after them in the incoming ranked order.
    static func merge(previous: [MediaTitle.ID], ranked: [MediaTitle]) -> [MediaTitle] {
        guard !previous.isEmpty else { return ranked }
        let byID = Dictionary(ranked.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var seen: Set<MediaTitle.ID> = []
        var result: [MediaTitle] = []
        result.reserveCapacity(ranked.count)
        for id in previous {
            if let title = byID[id], seen.insert(id).inserted { result.append(title) }
        }
        for title in ranked where seen.insert(title.id).inserted {
            result.append(title)
        }
        return result
    }
}

/// The order a list was last shown in, valid only while `key` (audience, filters, services) holds.
struct TitleOrderSnapshot: Equatable {
    var key = ""
    var ids: [MediaTitle.ID] = []

    func ordered(_ ranked: [MediaTitle], key: String) -> [MediaTitle] {
        StableTitleOrder.merge(previous: self.key == key ? ids : [], ranked: ranked)
    }

    /// Puts an undone swipe back on top, wherever its score would have placed it.
    mutating func moveToFront(_ id: MediaTitle.ID) {
        ids.removeAll { $0 == id }
        ids.insert(id, at: 0)
    }
}
