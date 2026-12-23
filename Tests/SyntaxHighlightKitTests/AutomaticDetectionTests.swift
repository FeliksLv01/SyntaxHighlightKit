import XCTest
@testable import SyntaxHighlightKit

final class AutomaticDetectionTests: XCTestCase {
    func testKeywordsContributeAtTopLevel() throws {
        let engine = try NativeHighlighter()
        let code = "func add(_ a: Int) -> Int { return a + 1 }"
        let best = try XCTUnwrap(engine.detect(code, candidates: ["css", "swift", "kotlin"], depth: 0))
        XCTAssertEqual(best.0, "swift")
        XCTAssertEqual(best.1.score, 5)
        XCTAssertEqual(best.1.tokens, try engine.tokens(for: code, language: "swift"))
    }

    func testEqualScoresPreserveCandidateOrder() throws {
        let engine = try NativeHighlighter()
        for candidates in [["javascript", "cpp"], ["cpp", "javascript"]] {
            let best = try XCTUnwrap(engine.detect("const answer = 1;", candidates: candidates, depth: 0))
            XCTAssertEqual(best.0, candidates[0])
            XCTAssertEqual(best.1.score, 1)
        }
    }

    func testKeywordLimitIsPerScanAndDoesNotTruncateTokens() throws {
        let engine = try NativeHighlighter()
        for count in [12, 1] {
            let code = String(repeating: "SELECT ", count: count)
            let (_, result) = try XCTUnwrap(engine.detect(code, candidates: ["sql"], depth: 0))
            XCTAssertEqual(result.score, Double(min(count, 7)))
            XCTAssertEqual(result.tokens.count, count)
        }
    }

    func testExplicitLanguageSkipsScoringWithoutChangingTokens() throws {
        let engine = try NativeHighlighter()
        let code = "// this is a test of the system"
        let (_, detected) = try XCTUnwrap(engine.detect(code, candidates: ["javascript"], depth: 0))
        XCTAssertEqual(detected.score, 2)
        let direct = try ScannerSession(engine, grammar: engine.grammar("javascript"), source: code,
                                        depth: 0, strict: true).run()
        XCTAssertEqual(direct.score, 0)
        XCTAssertEqual(direct.tokens, detected.tokens)
    }

    func testAutomaticTokensUseTheWinnerOrPlainText() throws {
        let engine = try NativeHighlighter()
        let code = #"{ "answer": true }"#
        XCTAssertEqual(try engine.automaticTokens(for: code), try engine.tokens(for: code, language: "json"))
        XCTAssertEqual(try engine.automaticTokens(for: ""), [])
        XCTAssertNil(try engine.detect("👋", candidates: ["javascript", "python"], depth: 0))
        XCTAssertEqual(try engine.tokens(for: code, language: "unknown-language"), [])
    }

    func testDetectPreservesExistingCacheWhenNoCandidateWins() throws {
        let engine = try NativeHighlighter(maximumCachedLanguages: 1)
        let swiftGrammar = try engine.grammar("swift")
        XCTAssertNil(try engine.detect("👋", candidates: ["javascript", "python"], depth: 0))
        XCTAssertTrue(try engine.grammar("swift") === swiftGrammar)
    }
}
