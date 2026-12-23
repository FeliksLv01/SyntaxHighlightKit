import Foundation
import XCTest
@testable import SyntaxHighlightKit

struct TestBaseline: Decodable {
    let swiftInvocationScope: Bool
    let languages, patterns, fastPatterns, fastLanguages, cases, illegal, tokens: Int

    static func load(_ version: String) throws -> Self {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "Baselines", withExtension: "json"))
        let data = try Data(contentsOf: url)
        let versions = try JSONDecoder().decode([String: Self].self, from: data)
        return try XCTUnwrap(versions[version], "Missing upstream baseline for " + version)
    }
}

final class CompatibilityTests: XCTestCase {
    struct Fixture: Decodable {
        let illegal: Bool
        let name: String
        let language: String
        let code: String
        let tokens: [Span]
        let automatic: Detection?
    }

    struct Detection: Decodable {
        let language: String?
        let score: Double
        let tokens: [Span]
    }

    struct Span: Decodable, Equatable {
        let scope: String
        let location: Int
        let length: Int

        init(_ token: HighlightToken) {
            scope = token.scope
            location = token.range.location
            length = token.range.length
        }
    }

    func testAllPatternsCompile() throws {
        let highlighter = try SyntaxHighlighter()
        XCTAssertEqual(highlighter.languages.count, try TestBaseline.load(highlighter.version).languages)
        for id in highlighter.languages {
            let grammar = try highlighter.grammar(id)
            for index in grammar.patterns.indices {
                do { _ = try grammar.regex(index) }
                catch { XCTFail("\(id) #\(index) \(grammar.patterns[index].prefix(150))") }
            }
        }
    }

    func testUpstream() throws {
        guard let path = ProcessInfo.processInfo.environment["NATIVE_FIXTURES"] else {
            throw XCTSkip("Run Tools/check.sh to compare against highlight.js")
        }
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        let fixtures = try JSONDecoder().decode([Fixture].self, from: data)
        let engine = try SyntaxHighlighter()
        let baseline = try TestBaseline.load(engine.version)
        XCTAssertEqual(fixtures.count, baseline.cases)
        XCTAssertEqual(fixtures.reduce(0) { $0 + $1.tokens.count }, baseline.tokens)
        XCTAssertEqual(Set(fixtures.compactMap { engine.canonicalLanguage($0.language) }), Set(engine.languages))
        XCTAssertEqual(fixtures.filter { $0.illegal }.count, baseline.illegal)
        // Keep all candidates warm during the corpus run. Production cache limits are unchanged.
        let detector = try SyntaxHighlighter(maximumCachedLanguages: engine.languages.count)
        let samples = fixtures.filter { $0.name.hasPrefix("detect/") }
        XCTAssertFalse(samples.isEmpty)
        for item in samples {
            let expected = try XCTUnwrap(item.automatic, "Regenerate fixtures with Tools/check.sh: " + item.name)
            let best = try detector.detect(item.code, candidates: [], depth: 0)
            XCTAssertEqual(best?.0, expected.language, item.name)
            XCTAssertEqual(best?.1.score ?? 0, expected.score, accuracy: 1e-9, item.name)
            XCTAssertTrue((best?.1.tokens ?? []).map(Span.init) == expected.tokens, "Automatic tokens: " + item.name)
        }
        print("AUTODETECT \(samples.count) samples")
        var failures = 0
        var languages = Set<String>()
        for item in fixtures {
            do {
                let actual = try engine.tokens(for: item.code, language: item.language).map(Span.init)
                let strict = try engine.tokens(for: item.code, language: item.language, ignoreIllegals: false).map(Span.init)
                XCTAssertTrue(strict == (item.illegal ? [] : item.tokens), "Strict mode mismatch in " + item.name)
                if actual == item.tokens { continue }
                let i = zip(actual, item.tokens).prefix(while: ==).count
                func describe(_ spans: [Span]) -> String {
                    guard i < spans.count else { return "EOF" }
                    return "\(spans[i].scope)@\(spans[i].location)+\(spans[i].length)"
                }
                print("DIFF \(item.name) expected \(describe(item.tokens)), got \(describe(actual))")
            } catch {
                print("THROW \(item.name) \(error)")
            }
            failures += 1
            languages.insert(item.language)
        }
        print("MATCHED \(fixtures.count - failures)/\(fixtures.count) with \(languages.count) languages differing")
        XCTAssertEqual(failures, 0)
    }
}
