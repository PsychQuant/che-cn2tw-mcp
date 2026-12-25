import Foundation
import XCTest

@testable import CheCn2TwMCPCore

final class TermDictionaryTests: XCTestCase {
    private var dataDir: URL!

    override func setUpWithError() throws {
        dataDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("che-cn2tw-mcp-tests-\(UUID().uuidString)")
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dataDir)
    }

    private func dictionary(_ terms: [(String, String)]) throws -> TermDictionary {
        let dictionary = try TermDictionary(dataDir: dataDir)
        try dictionary.replaceMainEntries(
            terms.map { TermEntry(cnTerm: $0.0, twTerm: $0.1, category: "資訊", source: "g0v-json") },
            source: "g0v-json")
        return dictionary
    }

    // MARK: - convert

    func testConvertReplacesEveryOccurrence() throws {
        let result = try dictionary([("软件", "軟體")]).convert(text: "软件和软件")
        XCTAssertEqual(result.text, "軟體和軟體")
        XCTAssertEqual(result.changes.map(\.position), [0, 3])
    }

    func testConvertTakesTheLongestTermFirst() throws {
        let result = try dictionary([("程序", "程式"), ("程序员", "程式設計師")]).convert(text: "程序员写程序")
        XCTAssertEqual(result.text, "程式設計師写程式")
        XCTAssertEqual(result.changes.map(\.original), ["程序员", "程序"])
    }

    func testConvertLeavesTextWithoutKnownTermsAlone() throws {
        let result = try dictionary([("软件", "軟體")]).convert(text: "今天天氣很好")
        XCTAssertEqual(result.text, "今天天氣很好")
        XCTAssertTrue(result.changes.isEmpty)
        XCTAssertEqual(try dictionary([("软件", "軟體")]).convert(text: "").text, "")
    }

    /// A shorter replacement before one that is already done at the end of the text.
    func testConvertShortensTextBeforeAnEarlierReplacementAtTheEnd() throws {
        let result = try dictionary([("人工智能", "人工智慧"), ("计算机", "電腦")])
            .convert(text: "计算机和人工智能")
        XCTAssertEqual(result.text, "電腦和人工智慧")
        XCTAssertEqual(result.changes.map(\.original), ["计算机", "人工智能"])
        XCTAssertEqual(result.changes.map(\.replacement), ["電腦", "人工智慧"])
        XCTAssertEqual(result.changes.map(\.position), [0, 3])
    }

    /// Replacements of several lengths, mixed with ASCII text and an emoji, in one text.
    func testConvertReportsPositionsInTheReturnedText() throws {
        let result = try dictionary([("智能手机", "智慧型手機"), ("计算机", "電腦"), ("软件", "軟體")])
            .convert(text: "A计算机🙂b智能手机,软件z计算机")
        XCTAssertEqual(result.text, "A電腦🙂b智慧型手機,軟體z電腦")
        for change in result.changes {
            XCTAssertTrue(result.text.dropFirst(change.position).hasPrefix(change.replacement), "\(change)")
        }
        XCTAssertEqual(result.changes.map(\.original), ["计算机", "智能手机", "软件", "计算机"])
    }

    func testConvertDoesNotLookAgainAtReplacedText() throws {
        // The replacement of the longer term contains the shorter term.
        let result = try dictionary([("甲乙丙", "丁甲乙"), ("甲乙", "戊己")]).convert(text: "甲乙丙甲乙")
        XCTAssertEqual(result.text, "丁甲乙戊己")
    }

    // MARK: - lookup, custom terms and storage

    func testLookupWorksInBothDirections() throws {
        let dictionary = try dictionary([("软件", "軟體")])
        XCTAssertEqual(dictionary.lookup(term: "软件").map(\.twTerm), ["軟體"])
        XCTAssertEqual(dictionary.lookup(term: "軟體").map(\.cnTerm), ["软件"])
        XCTAssertTrue(dictionary.lookup(term: "沒有這個詞").isEmpty)
    }

    func testACustomTermOverridesTheMainEntryAndCanBeRemoved() throws {
        let dictionary = try dictionary([("视频", "視訊")])
        try dictionary.addCustom(cn: "视频", tw: "影片", category: nil)
        XCTAssertEqual(dictionary.convert(text: "视频").text, "影片")
        XCTAssertTrue(try dictionary.removeCustom(cn: "视频"))
        XCTAssertEqual(dictionary.convert(text: "视频").text, "視訊")
        XCTAssertFalse(try dictionary.removeCustom(cn: "视频"))
    }

    func testTermsAreReadBackFromTheDataFolder() throws {
        try dictionary([("软件", "軟體")]).addCustom(cn: "视频", tw: "影片", category: "媒體")
        let reopened = try TermDictionary(dataDir: dataDir)
        XCTAssertEqual(reopened.convert(text: "软件视频").text, "軟體影片")
        XCTAssertEqual(reopened.stats().bySource, ["g0v-json": 1, "custom": 1])
    }
}
