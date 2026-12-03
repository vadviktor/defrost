import Foundation

public enum SearchStorageFilter: String, CaseIterable, Sendable, Identifiable {
    case all = "All Matches"
    case deepArchive = "DEEP_ARCHIVE"
    case restoredReady = "Restored / Ready"
    case standard = "STANDARD"

    public var id: String { rawValue }
}

public struct FuzzySearchMatch: Sendable, Hashable, Identifiable {
    public let item: S3ObjectItem
    public let score: Int
    public let keyMatchIndices: [Int]
    public let displayNameMatchIndices: [Int]

    public var id: String { item.id }

    public init(
        item: S3ObjectItem,
        score: Int,
        keyMatchIndices: [Int],
        displayNameMatchIndices: [Int]
    ) {
        self.item = item
        self.score = score
        self.keyMatchIndices = keyMatchIndices
        self.displayNameMatchIndices = displayNameMatchIndices
    }
}

public struct FuzzySearchEngine: Sendable {
    public init() {}

    public func search(
        candidates: [S3ObjectItem],
        query: String?,
        filter: SearchStorageFilter = .all,
        bucketScope: String? = nil
    ) -> [FuzzySearchMatch] {
        let normalizedQuery = (query ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered = candidates.filter { item in
            guard !item.isPrefix else { return false }
            if let bucketScope, !bucketScope.isEmpty,
               item.bucketName.caseInsensitiveCompare(bucketScope) != .orderedSame {
                return false
            }
            return Self.matchesFilter(item, filter: filter)
        }

        if normalizedQuery.isEmpty {
            return filtered.map {
                FuzzySearchMatch(item: $0, score: 0, keyMatchIndices: [], displayNameMatchIndices: [])
            }
        }

        var results: [FuzzySearchMatch] = []
        results.reserveCapacity(min(filtered.count, 256))

        for item in filtered {
            guard let match = Self.tryFuzzyMatch(target: item.key, query: normalizedQuery) else {
                continue
            }
            let keyCount = item.key.count
            let displayCount = item.displayName.count
            let fileNameStart = max(0, keyCount - displayCount)
            let displayIndices = match.indices.compactMap { idx in
                idx >= fileNameStart ? (idx - fileNameStart) : nil
            }
            results.append(
                FuzzySearchMatch(
                    item: item,
                    score: match.score,
                    keyMatchIndices: match.indices,
                    displayNameMatchIndices: displayIndices
                )
            )
        }

        return results.sorted { lhs, rhs in
            if lhs.score != rhs.score {
                return lhs.score > rhs.score
            }
            return lhs.item.displayName.localizedCaseInsensitiveCompare(rhs.item.displayName) == .orderedAscending
        }
    }

    public static func matchesFilter(_ item: S3ObjectItem, filter: SearchStorageFilter) -> Bool {
        switch filter {
        case .all:
            return true
        case .deepArchive:
            return item.storageClass == .deepArchive || item.storageClass == .glacier
        case .restoredReady:
            return item.restoreInfo.state == .ready
        case .standard:
            switch item.storageClass {
            case .standard, .standardIa, .oneZoneIa, .intelligentTiering, .glacierIr:
                return true
            default:
                return false
            }
        }
    }

    /// Case-insensitive subsequence matcher with bonuses for exact contiguous substrings,
    /// consecutive characters, and path/word boundary matches.
    public static func tryFuzzyMatch(target: String, query: String) -> (indices: [Int], score: Int)? {
        if query.isEmpty {
            return ([], 0)
        }

        let targetChars = Array(target.lowercased())
        let queryChars = Array(query.lowercased())
        if targetChars.isEmpty || queryChars.count > targetChars.count {
            return nil
        }

        // Prefer contiguous substring match for crisp highlighting and top score
        if let range = target.range(of: query, options: [.caseInsensitive]) {
            let startOffset = target.distance(from: target.startIndex, to: range.lowerBound)
            let indices = Array(startOffset..<(startOffset + queryChars.count))
            let score = 1000 + (queryChars.count * 20) - startOffset
            return (indices, score)
        }

        var positions: [Int] = []
        positions.reserveCapacity(queryChars.count)
        var qIdx = 0
        var prevMatch = -2
        var computedScore = 0

        for tIdx in 0..<targetChars.count where qIdx < queryChars.count {
            guard targetChars[tIdx] == queryChars[qIdx] else { continue }
            positions.append(tIdx)
            computedScore += 10

            if tIdx == prevMatch + 1 {
                computedScore += 15
            }
            if tIdx == 0 || isBoundaryChar(targetChars[tIdx - 1]) {
                computedScore += 12
            }

            prevMatch = tIdx
            qIdx += 1
        }

        guard qIdx == queryChars.count, let first = positions.first, let last = positions.last else {
            return nil
        }

        let span = last - first + 1
        computedScore -= max(0, span - queryChars.count)
        return (positions, computedScore)
    }

    private static func isBoundaryChar(_ c: Character) -> Bool {
        c == "/" || c == "-" || c == "_" || c == "." || c == " "
    }
}
