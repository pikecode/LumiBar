import Foundation

/// Ranked search result for a menu bar item.
public struct BarItemMatch: Equatable, Sendable {
    public let item: BarItemDescriptor
    public let score: Int

    public init(item: BarItemDescriptor, score: Int) {
        self.item = item
        self.score = score
    }
}

/// Pure-Swift fuzzy matcher for menu bar items (owner name, title, bundle ID, initials).
public enum BarItemMatcher {
    /// Filters and ranks items by relevance to `query`.
    /// Empty queries return all items sorted by section priority (hidden/alwaysHidden first, then visible) and x-position.
    public static func search(
        query: String,
        in items: [BarItemDescriptor]
    ) -> [BarItemMatch] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return items
                .sorted { lhs, rhs in
                    if sectionOrder(lhs.section) != sectionOrder(rhs.section) {
                        return sectionOrder(lhs.section) < sectionOrder(rhs.section)
                    }
                    return lhs.frameX < rhs.frameX
                }
                .map { BarItemMatch(item: $0, score: 1) }
        }

        let needle = trimmed.lowercased()
        var matches: [BarItemMatch] = []
        matches.reserveCapacity(items.count)

        for item in items {
            let bestScore = bestMatchScore(needle: needle, item: item)
            if bestScore > 0 {
                matches.append(BarItemMatch(item: item, score: bestScore))
            }
        }

        return matches.sorted { lhs, rhs in
            if lhs.score != rhs.score {
                return lhs.score > rhs.score
            }
            if sectionOrder(lhs.item.section) != sectionOrder(rhs.item.section) {
                return sectionOrder(lhs.item.section) < sectionOrder(rhs.item.section)
            }
            return lhs.item.displayName.localizedCaseInsensitiveCompare(rhs.item.displayName) == .orderedAscending
        }
    }

    private static func sectionOrder(_ section: BarSection) -> Int {
        switch section {
        case .hidden: return 0
        case .alwaysHidden: return 1
        case .visible: return 2
        }
    }

    private static func bestMatchScore(needle: String, item: BarItemDescriptor) -> Int {
        var best = 0
        best = max(best, scoreField(needle: needle, candidate: item.displayName(language: .zhHans), weight: 105))
        best = max(best, scoreField(needle: needle, candidate: item.displayName(language: .en), weight: 105))
        best = max(best, scoreField(needle: needle, candidate: item.ownerName, weight: 100))
        if let title = item.title {
            best = max(best, scoreField(needle: needle, candidate: title, weight: 80))
        }
        if let bundle = item.bundleIdentifier {
            best = max(best, scoreField(needle: needle, candidate: bundle, weight: 60))
        }
        return best
    }

    private static func scoreField(needle: String, candidate: String, weight: Int) -> Int {
        let lower = candidate.lowercased()
        guard !lower.isEmpty else { return 0 }

        if lower == needle {
            return weight + 100
        }
        if lower.hasPrefix(needle) {
            return weight + 70
        }
        if lower.contains(needle) {
            return weight + 45
        }

        // Acronym / camelCase initials match (e.g. "wc" -> "WeChat", "cc" -> "Control Center").
        let initials = extractInitials(from: candidate).lowercased()
        if !initials.isEmpty, initials.hasPrefix(needle) {
            return weight + 35
        }

        // Ordered subsequence fuzzy match.
        if isSubsequence(needle: needle, haystack: lower) {
            return weight + 15
        }

        return 0
    }

    private static func extractInitials(from text: String) -> String {
        var result = ""
        var previousWasBoundary = true
        for scalar in text.unicodeScalars {
            let isUpper = CharacterSet.uppercaseLetters.contains(scalar)
            let isAlnum = CharacterSet.alphanumerics.contains(scalar)
            if !isAlnum {
                previousWasBoundary = true
                continue
            }
            if previousWasBoundary || isUpper {
                result.unicodeScalars.append(scalar)
            }
            previousWasBoundary = false
        }
        return result
    }

    private static func isSubsequence(needle: String, haystack: String) -> Bool {
        var needleIndex = needle.startIndex
        var haystackIndex = haystack.startIndex
        while needleIndex < needle.endIndex && haystackIndex < haystack.endIndex {
            if needle[needleIndex] == haystack[haystackIndex] {
                needleIndex = needle.index(after: needleIndex)
            }
            haystackIndex = haystack.index(after: haystackIndex)
        }
        return needleIndex == needle.endIndex
    }
}
