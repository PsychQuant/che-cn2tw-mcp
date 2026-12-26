import Foundation

// MARK: - Models

public struct TermEntry: Codable, Equatable, Sendable {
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

    /// The dictionary of the current user, in `~/.che-cn2tw-mcp`.
    public convenience init() throws {
        let home = FileManager.default.homeDirectoryForCurrentUser
        try self.init(dataDir: home.appendingPathComponent(".che-cn2tw-mcp"))
    }

    /// A dictionary stored in another folder. Tests use this, so that they never
    /// read or change the user's own terms.
    public init(dataDir: URL) throws {
        self.dataDir = dataDir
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

    /// Replaces every known term, the longest term first. Text that was replaced once is
    /// not looked at again. `position` of a change is the index of the replacement in the
    /// returned text, counted in characters.
    public func convert(text: String) -> ConvertResult {
        // The text is kept as pieces, and only untouched pieces are searched. Indices are
        // therefore never carried over from one version of a string to the next.
        enum Piece {
            case untouched(Substring)
            case replaced(original: String, replacement: String)
        }

        var pieces: [Piece] = [.untouched(text[...])]

        for cnTerm in sortedCnTerms {
            guard let twEntry = cnLookup[cnTerm], text.range(of: cnTerm) != nil else { continue }
            pieces = pieces.flatMap { piece -> [Piece] in
                guard case .untouched(var rest) = piece else { return [piece] }
                var parts: [Piece] = []
                while let range = rest.range(of: cnTerm) {
                    if range.lowerBound > rest.startIndex {
                        parts.append(.untouched(rest[..<range.lowerBound]))
                    }
                    parts.append(.replaced(original: cnTerm, replacement: twEntry.twTerm))
                    rest = rest[range.upperBound...]
                }
                if !rest.isEmpty { parts.append(.untouched(rest)) }
                return parts
            }
        }

        var result = ""
        var changes: [ConvertChange] = []
        var position = 0
        for piece in pieces {
            switch piece {
            case .untouched(let part):
                result += part
                position += part.count
            case .replaced(let original, let replacement):
                changes.append(ConvertChange(original: original, replacement: replacement, position: position))
                result += replacement
                position += replacement.count
            }
        }
        return ConvertResult(text: result, changes: changes)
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
