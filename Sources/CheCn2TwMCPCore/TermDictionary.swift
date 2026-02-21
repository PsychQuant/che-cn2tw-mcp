import Foundation

// MARK: - Models

public struct TermEntry: Codable, Equatable {
    public let cnTerm: String
    public let twTerm: String
    public let category: String?
    public let source: String  // "g0v-json", "g0v-csv", "wikipedia", "custom"

    public init(cnTerm: String, twTerm: String, category: String? = nil, source: String) {
        self.cnTerm = cnTerm
        self.twTerm = twTerm
        self.category = category
        self.source = source
    }
}

public struct DictionaryData: Codable {
    public var entries: [TermEntry]
    public var lastUpdated: [String: Date]

    public init(entries: [TermEntry] = [], lastUpdated: [String: Date] = [:]) {
        self.entries = entries
        self.lastUpdated = lastUpdated
    }
}

public struct ConvertChange: Codable {
    public let original: String
    public let replacement: String
    public let position: Int
}

public struct ConvertResult: Codable {
    public let text: String
    public let changes: [ConvertChange]
}

public struct DictionaryStats: Codable {
    public let totalEntries: Int
    public let bySource: [String: Int]
    public let byCategory: [String: Int]
    public let lastUpdated: [String: String]
}

// MARK: - TermDictionary

public final class TermDictionary {
    private var mainData: DictionaryData
    private var customData: DictionaryData

    /// cn → TermEntry lookup, merged from main + custom (custom overrides main)
    private var cnLookup: [String: TermEntry] = [:]
    /// tw → TermEntry reverse lookup
    private var twLookup: [String: TermEntry] = [:]
    /// Sorted by cnTerm length descending for longest-match-first
    private var sortedCnTerms: [String] = []

    private let dataDir: URL
    private let dictionaryURL: URL
    private let customURL: URL

    public init() throws {
        let home = FileManager.default.homeDirectoryForCurrentUser
        dataDir = home.appendingPathComponent(".che-cn2tw-mcp")
        dictionaryURL = dataDir.appendingPathComponent("dictionary.json")
        customURL = dataDir.appendingPathComponent("custom.json")

        try FileManager.default.createDirectory(at: dataDir, withIntermediateDirectories: true)

        mainData = Self.loadData(from: dictionaryURL)
        customData = Self.loadData(from: customURL)
        rebuildLookups()
    }

    // MARK: - Persistence

    private static func loadData(from url: URL) -> DictionaryData {
        guard let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder.withISO8601().decode(DictionaryData.self, from: data) else {
            return DictionaryData()
        }
        return decoded
    }

    private func saveMain() throws {
        let data = try JSONEncoder.withISO8601().encode(mainData)
        try data.write(to: dictionaryURL, options: .atomic)
    }

    private func saveCustom() throws {
        let data = try JSONEncoder.withISO8601().encode(customData)
        try data.write(to: customURL, options: .atomic)
    }

    // MARK: - Lookup Rebuild

    private func rebuildLookups() {
        cnLookup = [:]
        twLookup = [:]

        // Main entries first
        for entry in mainData.entries {
            let trimmedCn = entry.cnTerm.trimmingCharacters(in: .whitespaces)
            let trimmedTw = entry.twTerm.trimmingCharacters(in: .whitespaces)
            guard !trimmedCn.isEmpty, !trimmedTw.isEmpty, trimmedCn != trimmedTw else { continue }
            cnLookup[trimmedCn] = entry
            twLookup[trimmedTw] = entry
        }

        // Custom overrides
        for entry in customData.entries {
            let trimmedCn = entry.cnTerm.trimmingCharacters(in: .whitespaces)
            let trimmedTw = entry.twTerm.trimmingCharacters(in: .whitespaces)
            guard !trimmedCn.isEmpty, !trimmedTw.isEmpty, trimmedCn != trimmedTw else { continue }
            cnLookup[trimmedCn] = entry
            twLookup[trimmedTw] = entry
        }

        // Sort by length descending for longest-match-first
        sortedCnTerms = cnLookup.keys.sorted { $0.count > $1.count }
    }

    // MARK: - Convert

    public func convert(text: String) -> ConvertResult {
        var result = text
        var changes: [ConvertChange] = []

        // Track replaced ranges to avoid overlapping replacements
        var replacedRanges: [Range<String.Index>] = []

        for cnTerm in sortedCnTerms {
            guard let twEntry = cnLookup[cnTerm] else { continue }
            var searchStart = result.startIndex

            while let range = result.range(of: cnTerm, range: searchStart..<result.endIndex) {
                // Check overlap with already-replaced ranges
                let overlaps = replacedRanges.contains { $0.overlaps(range) }
                if overlaps {
                    searchStart = range.upperBound
                    continue
                }

                let position = result.distance(from: result.startIndex, to: range.lowerBound)
                let lengthDiff = twEntry.twTerm.count - cnTerm.count

                result.replaceSubrange(range, with: twEntry.twTerm)

                let newUpperBound = result.index(range.lowerBound, offsetBy: twEntry.twTerm.count)
                let newRange = range.lowerBound..<newUpperBound

                // Adjust existing ranges after this replacement
                replacedRanges = replacedRanges.map { existingRange in
                    if existingRange.lowerBound >= range.upperBound {
                        let newLower = result.index(existingRange.lowerBound, offsetBy: lengthDiff)
                        let newUpper = result.index(existingRange.upperBound, offsetBy: lengthDiff)
                        return newLower..<newUpper
                    }
                    return existingRange
                }

                replacedRanges.append(newRange)
                changes.append(ConvertChange(original: cnTerm, replacement: twEntry.twTerm, position: position))

                searchStart = newUpperBound
            }
        }

        // Sort changes by position
        let sortedChanges = changes.sorted { $0.position < $1.position }
        return ConvertResult(text: result, changes: sortedChanges)
    }

    // MARK: - Lookup

    public func lookup(term: String) -> [TermEntry] {
        var results: [TermEntry] = []
        if let entry = cnLookup[term] {
            results.append(entry)
        }
        if let entry = twLookup[term], !results.contains(entry) {
            results.append(entry)
        }
        return results
    }

    // MARK: - Search

    public func search(query: String, limit: Int = 20) -> [TermEntry] {
        let lowerQuery = query.lowercased()
        var seen = Set<String>()
        var results: [TermEntry] = []

        for (cn, entry) in cnLookup {
            guard results.count < limit else { break }
            if cn.lowercased().contains(lowerQuery) || entry.twTerm.lowercased().contains(lowerQuery) {
                let key = "\(cn)→\(entry.twTerm)"
                if !seen.contains(key) {
                    seen.insert(key)
                    results.append(entry)
                }
            }
        }
        return results
    }

    // MARK: - Categories

    public func categories() -> [String: Int] {
        var counts: [String: Int] = [:]
        for (_, entry) in cnLookup {
            let cat = entry.category ?? "未分類"
            counts[cat, default: 0] += 1
        }
        return counts
    }

    // MARK: - Custom Term Management

    public func addCustom(cn: String, tw: String, category: String?) throws {
        // Remove existing with same cnTerm
        customData.entries.removeAll { $0.cnTerm == cn }
        customData.entries.append(TermEntry(cnTerm: cn, twTerm: tw, category: category, source: "custom"))
        try saveCustom()
        rebuildLookups()
    }

    public func removeCustom(cn: String) throws -> Bool {
        let before = customData.entries.count
        customData.entries.removeAll { $0.cnTerm == cn }
        if customData.entries.count == before { return false }
        try saveCustom()
        rebuildLookups()
        return true
    }

    // MARK: - Update from external sources

    public func replaceMainEntries(_ entries: [TermEntry], source: String) throws {
        // Remove old entries from this source
        mainData.entries.removeAll { $0.source == source }
        mainData.entries.append(contentsOf: entries)
        mainData.lastUpdated[source] = Date()
        try saveMain()
        rebuildLookups()
    }

    public func replaceAllMainEntries(_ entries: [TermEntry], sources: [String]) throws {
        for source in sources {
            mainData.entries.removeAll { $0.source == source }
        }
        mainData.entries.append(contentsOf: entries)
        for source in sources {
            mainData.lastUpdated[source] = Date()
        }
        try saveMain()
        rebuildLookups()
    }

    // MARK: - Stats

    public func stats() -> DictionaryStats {
        let formatter = ISO8601DateFormatter()

        var bySource: [String: Int] = [:]
        var byCategory: [String: Int] = [:]

        for (_, entry) in cnLookup {
            bySource[entry.source, default: 0] += 1
            let cat = entry.category ?? "未分類"
            byCategory[cat, default: 0] += 1
        }

        var lastUpdated: [String: String] = [:]
        for (source, date) in mainData.lastUpdated {
            lastUpdated[source] = formatter.string(from: date)
        }
        for (source, date) in customData.lastUpdated {
            lastUpdated[source] = formatter.string(from: date)
        }

        return DictionaryStats(
            totalEntries: cnLookup.count,
            bySource: bySource,
            byCategory: byCategory,
            lastUpdated: lastUpdated
        )
    }
}

// MARK: - JSON Coder Helpers

extension JSONEncoder {
    static func withISO8601() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }
}

extension JSONDecoder {
    static func withISO8601() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
