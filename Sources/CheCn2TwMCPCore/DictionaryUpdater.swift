import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking  // URLSession lives here on Linux
#endif

public enum UpdateSource: String, CaseIterable, Sendable {
    case g0vJSON = "g0v-json"
    case g0vCSV = "g0v-csv"
    case wikipedia = "wikipedia"
}

public struct UpdateResult: Sendable {
    public let source: UpdateSource
    public let entriesCount: Int
    public let error: String?
}

public final class DictionaryUpdater: Sendable {
    private let session: URLSession

    public init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        session = URLSession(configuration: config)
    }

    // MARK: - Public API

    /// Runs on the actor of the caller, which owns the dictionary.
    public nonisolated(nonsending) func update(sources: [UpdateSource], dictionary: TermDictionary) async -> [UpdateResult] {
        var results: [UpdateResult] = []

        for source in sources {
            let result: UpdateResult
            do {
                let entries: [TermEntry]
                switch source {
                case .g0vJSON:
                    entries = try await fetchG0vJSON()
                case .g0vCSV:
                    entries = try await fetchG0vCSV()
                case .wikipedia:
                    entries = try await fetchWikipedia()
                }
                try dictionary.replaceMainEntries(entries, source: source.rawValue)
                result = UpdateResult(source: source, entriesCount: entries.count, error: nil)
            } catch {
                result = UpdateResult(source: source, entriesCount: 0, error: error.localizedDescription)
            }
            results.append(result)
        }

        return results
    }

    // MARK: - g0v JSON (=同實異名.json)

    /// Format: { "詞彙名": ";台灣用語;大陸用語", ... }
    private func fetchG0vJSON() async throws -> [TermEntry] {
        let url = URL(string: "https://raw.githubusercontent.com/g0v/moedict-data-csld/master/%3D%E5%90%8C%E5%AF%A6%E7%95%B0%E5%90%8D.json")!
        let (data, response) = try await session.data(from: url)
        try validateResponse(response)

        guard let dict = try JSONSerialization.jsonObject(with: data) as? [String: String] else {
            throw UpdateError.parseError("g0v JSON: unexpected format")
        }

        var entries: [TermEntry] = []
        for (_, value) in dict {
            // value format: ";台灣用語;大陸用語" or variations
            let parts = value.split(separator: ";", omittingEmptySubsequences: false)
            // parts[0] = "" (before first ;), parts[1] = 台灣, parts[2] = 大陸
            guard parts.count >= 3 else { continue }
            let twTerm = String(parts[1]).trimmingCharacters(in: .whitespaces)
            let cnTerm = String(parts[2]).trimmingCharacters(in: .whitespaces)
            guard !twTerm.isEmpty, !cnTerm.isEmpty, twTerm != cnTerm else { continue }
            entries.append(TermEntry(cnTerm: cnTerm, twTerm: twTerm, category: nil, source: "g0v-json"))
        }
        return entries
    }

    // MARK: - g0v CSV (同實異名.csv)

    /// Tab-delimited CSV with headers. Key columns: 臺1 (Taiwan), 陸1 (China), 類別
    private func fetchG0vCSV() async throws -> [TermEntry] {
        let url = URL(string: "https://raw.githubusercontent.com/g0v/moedict-data-csld/master/%E5%85%A9%E5%B2%B8%E4%B8%89%E5%9C%B0%E9%9B%BB%E8%85%A6%E8%B3%87%E8%A8%8A%E5%90%8C%E5%AF%A6%E7%95%B0%E5%90%8D.csv")!
        let (data, response) = try await session.data(from: url)
        try validateResponse(response)

        guard let text = String(data: data, encoding: .utf8) else {
            throw UpdateError.parseError("g0v CSV: failed to decode UTF-8")
        }

        let lines = text.components(separatedBy: .newlines)
        guard let headerLine = lines.first else {
            throw UpdateError.parseError("g0v CSV: empty file")
        }

        // Find column indices
        let headers = headerLine.split(separator: "\t").map { String($0).trimmingCharacters(in: .whitespaces) }
        let twIdx = headers.firstIndex { $0.contains("臺1") || $0.contains("台1") }
        let cnIdx = headers.firstIndex { $0.contains("陸1") }
        let catIdx = headers.firstIndex { $0.contains("類別") || $0.contains("category") }

        guard let twCol = twIdx, let cnCol = cnIdx else {
            throw UpdateError.parseError("g0v CSV: cannot find 臺1/陸1 columns in headers: \(headers)")
        }

        var entries: [TermEntry] = []
        for line in lines.dropFirst() {
            let cols = line.split(separator: "\t", omittingEmptySubsequences: false).map { String($0) }
            guard cols.count > max(twCol, cnCol) else { continue }

            let twTerm = cols[twCol].trimmingCharacters(in: .whitespaces)
            let cnTerm = cols[cnCol].trimmingCharacters(in: .whitespaces)
            let category = catIdx.flatMap { $0 < cols.count ? cols[$0].trimmingCharacters(in: .whitespaces) : nil }

            guard !twTerm.isEmpty, !cnTerm.isEmpty, twTerm != cnTerm else { continue }
            entries.append(TermEntry(
                cnTerm: cnTerm,
                twTerm: twTerm,
                category: category?.isEmpty == true ? nil : category,
                source: "g0v-csv"
            ))
        }
        return entries
    }

    // MARK: - Wikipedia

    /// Parse "漢語地區用詞差異列表" via MediaWiki API
    private func fetchWikipedia() async throws -> [TermEntry] {
        var allEntries: [TermEntry] = []

        // Main page + known sub-pages
        let pages = [
            "兩岸四地用語差異",
            "海峽兩岸術語差異"
        ]

        for page in pages {
            let entries = try await fetchWikipediaPage(page)
            allEntries.append(contentsOf: entries)
        }

        return allEntries
    }

    private func fetchWikipediaPage(_ title: String) async throws -> [TermEntry] {
        guard let encodedTitle = title.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else {
            throw UpdateError.parseError("Wikipedia: failed to encode title")
        }

        let urlString = "https://zh.wikipedia.org/w/api.php?action=parse&page=\(encodedTitle)&prop=wikitext&format=json&utf8=1"
        guard let url = URL(string: urlString) else {
            throw UpdateError.parseError("Wikipedia: invalid URL")
        }

        let (data, response) = try await session.data(from: url)
        try validateResponse(response)

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let parse = json["parse"] as? [String: Any],
              let wikitext = parse["wikitext"] as? [String: Any],
              let text = wikitext["*"] as? String else {
            // Page might not exist, return empty
            return []
        }

        return parseWikitext(text)
    }

    /// Parse wikitext tables to extract 台灣/大陸 term pairs
    private func parseWikitext(_ wikitext: String) -> [TermEntry] {
        var entries: [TermEntry] = []
        let lines = wikitext.components(separatedBy: .newlines)

        var inTable = false
        var headerCols: [String] = []
        var twColIdx: Int?
        var cnColIdx: Int?
        var currentCategory: String?

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            // Detect section headers for category
            if trimmed.hasPrefix("==") && trimmed.hasSuffix("==") {
                let header = trimmed.replacingOccurrences(of: "=", with: "").trimmingCharacters(in: .whitespaces)
                if !header.isEmpty {
                    currentCategory = header
                }
            }

            // Table start
            if trimmed.hasPrefix("{|") {
                inTable = true
                headerCols = []
                twColIdx = nil
                cnColIdx = nil
                continue
            }

            // Table end
            if trimmed == "|}" {
                inTable = false
                continue
            }

            guard inTable else { continue }

            // Header row
            if trimmed.hasPrefix("!") {
                let cells = trimmed.split(separator: "!!")
                    .map { String($0).trimmingCharacters(in: .whitespaces) }
                if !cells.isEmpty {
                    headerCols = cells.map { cleanWikiMarkup($0) }

                    for (i, col) in headerCols.enumerated() {
                        let lower = col.lowercased()
                        if lower.contains("臺灣") || lower.contains("台灣") || lower.contains("台湾") {
                            twColIdx = i
                        }
                        if lower.contains("中國大陸") || lower.contains("大陸") || lower.contains("大陆")
                            || lower.contains("中国大陆") {
                            cnColIdx = i
                        }
                    }
                }
                continue
            }

            // Data row
            if trimmed.hasPrefix("|-") { continue }

            if trimmed.hasPrefix("|"), let twIdx = twColIdx, let cnIdx = cnColIdx {
                let rowText = String(trimmed.dropFirst()) // remove leading |
                let cells = rowText.split(separator: "||")
                    .map { cleanWikiMarkup(String($0).trimmingCharacters(in: .whitespaces)) }

                guard cells.count > max(twIdx, cnIdx) else { continue }

                let twTerm = cells[twIdx].trimmingCharacters(in: .whitespaces)
                let cnTerm = cells[cnIdx].trimmingCharacters(in: .whitespaces)

                guard !twTerm.isEmpty, !cnTerm.isEmpty, twTerm != cnTerm,
                      twTerm.count < 20, cnTerm.count < 20 else { continue }

                entries.append(TermEntry(
                    cnTerm: cnTerm,
                    twTerm: twTerm,
                    category: currentCategory,
                    source: "wikipedia"
                ))
            }
        }

        return entries
    }

    /// Remove wiki markup: [[link|display]] → display, '''bold''' → bold, etc.
    private func cleanWikiMarkup(_ text: String) -> String {
        var result = text

        // Remove ! prefix from header cells
        if result.hasPrefix("!") {
            result = String(result.dropFirst())
        }

        // [[link|display]] → display
        while let start = result.range(of: "[["), let end = result.range(of: "]]", range: start.upperBound..<result.endIndex) {
            let inner = String(result[start.upperBound..<end.lowerBound])
            let display = inner.split(separator: "|").last.map(String.init) ?? inner
            result.replaceSubrange(start.lowerBound..<end.upperBound, with: display)
        }

        // Remove ''' and ''
        result = result.replacingOccurrences(of: "'''", with: "")
        result = result.replacingOccurrences(of: "''", with: "")

        // Remove <ref>...</ref>
        while let start = result.range(of: "<ref"), let end = result.range(of: "</ref>", range: start.lowerBound..<result.endIndex) {
            result.replaceSubrange(start.lowerBound..<end.upperBound, with: "")
        }
        // Self-closing <ref ... />
        while let start = result.range(of: "<ref"), let end = result.range(of: "/>", range: start.lowerBound..<result.endIndex) {
            result.replaceSubrange(start.lowerBound..<end.upperBound, with: "")
        }

        return result.trimmingCharacters(in: .whitespaces)
    }

    // MARK: - Helpers

    private func validateResponse(_ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse else {
            throw UpdateError.networkError("Invalid response")
        }
        guard (200...299).contains(http.statusCode) else {
            throw UpdateError.networkError("HTTP \(http.statusCode)")
        }
    }
}

// MARK: - Errors

public enum UpdateError: LocalizedError {
    case networkError(String)
    case parseError(String)

    public var errorDescription: String? {
        switch self {
        case .networkError(let msg): return "Network error: \(msg)"
        case .parseError(let msg): return "Parse error: \(msg)"
        }
    }
}
