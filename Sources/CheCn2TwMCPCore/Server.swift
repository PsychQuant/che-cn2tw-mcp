import Foundation
import MCP
#if canImport(CheMCPKit)
import CheMCPKit
#endif

/// An actor, so that no two requests change the dictionary at the same time.
public actor CheCn2TwMCPServer {
    private let server: Server
    private let tools: [Tool]
    private let dictionary: TermDictionary
    private let updater: DictionaryUpdater

    public init() async throws {
        dictionary = try TermDictionary()
        updater = DictionaryUpdater()
        tools = Self.defineTools()

        server = Server(
            name: "che-cn2tw-mcp",
            version: "0.1.0",
            capabilities: .init(tools: .init())
        )

        await registerHandlers()
    }

    /// Serves standard input and output until the input ends, and then ends the process.
    public func run() async -> Never {
        #if canImport(CheMCPKit)
        await StdioServer.run(server)
        #else
        do {
            try await server.start(transport: StdioTransport())
            try await server.waitUntilFinished()
        } catch {
            FileHandle.standardError.write(Data("Error: \(error)\n".utf8))
            exit(1)
        }
        exit(0)
        #endif
    }

    // MARK: - Tool Definitions

    private static func defineTools() -> [Tool] {
        [
            tool("convert_text",
                 description: "偵測並替換中國大陸用語為台灣繁體中文慣用語。回傳轉換後的文字及變更清單。",
                 properties: [
                    "text": prop("string", "要轉換的文字"),
                 ],
                 required: ["text"]),

            tool("lookup_term",
                 description: "查詢一個詞的大陸↔台灣對照。可輸入大陸或台灣用語。",
                 properties: [
                    "term": prop("string", "要查詢的詞彙"),
                 ],
                 required: ["term"]),

            tool("search_terms",
                 description: "模糊搜尋詞庫，支援大陸或台灣用語。",
                 properties: [
                    "query": prop("string", "搜尋關鍵字"),
                    "limit": prop("integer", "回傳上限（預設 20）"),
                 ],
                 required: ["query"]),

            tool("list_categories",
                 description: "列出所有詞彙分類及各分類的詞條數量。",
                 properties: [:],
                 required: []),

            tool("add_term",
                 description: "新增自訂的大陸→台灣用語對照。會存入 ~/.che-tw-terms-mcp/custom.json。",
                 properties: [
                    "cn_term": prop("string", "大陸用語"),
                    "tw_term": prop("string", "台灣用語"),
                    "category": prop("string", "分類（選填，如：科技、食物、日常）"),
                 ],
                 required: ["cn_term", "tw_term"]),

            tool("remove_term",
                 description: "移除自訂的用語對照（僅限 custom.json 中的詞條）。",
                 properties: [
                    "cn_term": prop("string", "要移除的大陸用語"),
                 ],
                 required: ["cn_term"]),

            tool("update_dictionary",
                 description: "從線上來源更新詞庫。支援 g0v 教育部資料和 Wikipedia 兩岸用語列表。",
                 properties: [
                    "source": prop("string", "更新來源：all（預設）、g0v、wikipedia"),
                 ],
                 required: []),

            tool("get_stats",
                 description: "顯示詞庫統計資訊，包括詞條數量、來源分布、分類分布、最後更新時間。",
                 properties: [:],
                 required: []),
        ]
    }

    // MARK: - Handler Registration

    private func registerHandlers() async {
        await server.setHandler(for: ListTools.self) { _, _ in
            ListTools.Result(tools: self.tools)
        }

        await server.setHandler(for: CallTool.self) { params, _ in
            await self.handleToolCall(name: params.name, arguments: params.arguments ?? [:])
        }
    }

    // MARK: - Tool Call Dispatch

    private func handleToolCall(name: String, arguments args: [String: Value]) async -> CallTool.Result {
        do {
            switch name {
            case "convert_text":
                guard let text = args["text"]?.stringValue else {
                    return errorResult("text is required")
                }
                let result = dictionary.convert(text: text)
                return jsonResult(result)

            case "lookup_term":
                guard let term = args["term"]?.stringValue else {
                    return errorResult("term is required")
                }
                let entries = dictionary.lookup(term: term)
                if entries.isEmpty {
                    return textResult("找不到「\(term)」的對照詞彙。")
                }
                return jsonResult(entries)

            case "search_terms":
                guard let query = args["query"]?.stringValue else {
                    return errorResult("query is required")
                }
                let limit = args["limit"]?.intValue ?? 20
                let entries = dictionary.search(query: query, limit: limit)
                if entries.isEmpty {
                    return textResult("找不到包含「\(query)」的詞彙。")
                }
                return jsonResult(entries)

            case "list_categories":
                let cats = dictionary.categories()
                if cats.isEmpty {
                    return textResult("詞庫尚無資料，請先執行 update_dictionary。")
                }
                return jsonResult(cats)

            case "add_term":
                guard let cn = args["cn_term"]?.stringValue else {
                    return errorResult("cn_term is required")
                }
                guard let tw = args["tw_term"]?.stringValue else {
                    return errorResult("tw_term is required")
                }
                let category = args["category"]?.stringValue
                try dictionary.addCustom(cn: cn, tw: tw, category: category)
                return textResult("已新增自訂對照：「\(cn)」→「\(tw)」")

            case "remove_term":
                guard let cn = args["cn_term"]?.stringValue else {
                    return errorResult("cn_term is required")
                }
                let removed = try dictionary.removeCustom(cn: cn)
                if removed {
                    return textResult("已移除自訂對照：「\(cn)」")
                } else {
                    return textResult("找不到自訂對照「\(cn)」（僅能移除 custom.json 中的詞條）。")
                }

            case "update_dictionary":
                let sourceArg = args["source"]?.stringValue ?? "all"
                let sources: [UpdateSource]
                switch sourceArg.lowercased() {
                case "g0v":
                    sources = [.g0vJSON, .g0vCSV]
                case "wikipedia":
                    sources = [.wikipedia]
                case "all":
                    sources = UpdateSource.allCases
                default:
                    return errorResult("Invalid source: \(sourceArg). Use: all, g0v, wikipedia")
                }

                let results = await updater.update(sources: sources, dictionary: dictionary)
                var lines: [String] = ["詞庫更新結果："]
                for r in results {
                    if let err = r.error {
                        lines.append("  ✗ \(r.source.rawValue): 失敗 — \(err)")
                    } else {
                        lines.append("  ✓ \(r.source.rawValue): \(r.entriesCount) 筆")
                    }
                }
                let stats = dictionary.stats()
                lines.append("\n合計：\(stats.totalEntries) 筆詞條")
                return textResult(lines.joined(separator: "\n"))

            case "get_stats":
                let stats = dictionary.stats()
                return jsonResult(stats)

            default:
                return errorResult("Unknown tool: \(name)")
            }
        } catch {
            return errorResult(error.localizedDescription)
        }
    }

    // MARK: - Result Helpers

    private func textResult(_ text: String) -> CallTool.Result {
        CallTool.Result(content: [.text(text)])
    }

    private func errorResult(_ message: String) -> CallTool.Result {
        CallTool.Result(content: [.text("Error: \(message)")], isError: true)
    }

    private func jsonResult<T: Encodable>(_ value: T) -> CallTool.Result {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(value),
           let str = String(data: data, encoding: .utf8) {
            return CallTool.Result(content: [.text(str)])
        }
        return errorResult("Failed to serialize response")
    }

    // MARK: - Schema Builder Helpers

    private static func prop(_ type: String, _ description: String) -> Value {
        .object([
            "type": .string(type),
            "description": .string(description)
        ])
    }

    private static func tool(
        _ name: String,
        description: String,
        properties: [String: Value],
        required: [String]
    ) -> Tool {
        Tool(
            name: name,
            description: description,
            inputSchema: .object([
                "type": .string("object"),
                "properties": .object(properties),
                "required": .array(required.map { .string($0) })
            ])
        )
    }
}
