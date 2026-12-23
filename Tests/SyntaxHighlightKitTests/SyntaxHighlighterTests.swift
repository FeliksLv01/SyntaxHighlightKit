import Foundation
import XCTest
import SyntaxHighlightKit
#if canImport(UIKit)
    import UIKit
#endif

final class SyntaxHighlighterTests: XCTestCase {
    func testAliasesAndUnknownNames() throws {
        let h = try SyntaxHighlighter()
        for (alias, target) in [(" PY\n", "python"), ("objc", "objectivec"), ("TSX", "typescript"),
                                ("html", "xml"), ("C++", "cpp"), ("rs", "rust"), ("yml", "yaml")] {
            XCTAssertEqual(h.canonicalLanguage(alias), target)
        }
        XCTAssertNil(h.canonicalLanguage("../registry"))
        XCTAssertEqual(try h.tokens(for: "let n = 1", language: "unknown"), [])
        XCTAssertEqual(try h.tokens(for: "", language: "swift"), [])
    }

    func testFilteredRulesAreReconsideredForLaterInput() throws {
        let engine = try SyntaxHighlighter()
        func values(_ source: String, _ scope: String) throws -> [String] {
            try engine.tokens(for: source, language: "swift")
                .filter { $0.scope == scope }
                .map { (source as NSString).substring(with: $0.range) }
        }
        let invokes = try TestBaseline.load(engine.version).swiftInvocationScope
        let prefix = "let s = \"中文 (\"; foo(1); run "
        XCTAssertEqual(try values(prefix, "title.function.invoke"), invokes ? ["foo"] : [])
        let full = prefix + "(x: #selector(hello)); print(\"x\")"
        XCTAssertEqual(try values(full, "title.function.invoke"), invokes ? ["foo", "run"] : [])
        XCTAssertTrue(try values(full, "keyword").contains("#selector"))
        XCTAssertEqual(try values("let n = #selector(hello)", invokes ? "title.function.invoke" : "keyword"), invokes ? ["#selector"] : ["let", "#selector"])
        XCTAssertEqual(try values(full, "built_in"), ["print"])
        XCTAssertEqual(try values(prefix, "title.function.invoke"), invokes ? ["foo"] : [])
        let comment = "// this is some text "
        XCTAssertEqual(try values(comment, "doctag"), [])
        XCTAssertEqual(try values(comment + "TODO: update", "doctag"), ["TODO:"])
        XCTAssertEqual(try values("/* one two three /* FIXME: nested */ */", "doctag"), ["FIXME:"])
    }

    func testIllegalSyntaxAndRecovery() throws {
        let h = try SyntaxHighlighter()
        let code = #"{ "a": 1, invalid }"#
        let normal = try h.tokens(for: code, language: "json")
        XCTAssertFalse(normal.isEmpty)
        XCTAssertTrue(try h.tokens(for: code, language: "json", ignoreIllegals: false).isEmpty)
        XCTAssertEqual(try h.tokens(for: code, language: "json"), normal)
    }

    func testUnicodeAndStreamingPrefixes() throws {
        let h = try SyntaxHighlighter(maximumCachedLanguages: 1)
        let source = "let s = \"👩🏽‍💻订单 e\u{301}\"\r\n// 你好\nlet n = 123"
        for end in source.indices {
            let prefix = String(source[..<end])
            for token in try h.tokens(for: prefix, language: "swift") {
                XCTAssertGreaterThan(token.range.length, 0)
                XCTAssertLessThanOrEqual(NSMaxRange(token.range), prefix.utf16.count)
            }
        }
        let spans = try h.tokens(for: source, language: "swift")
        XCTAssertTrue(spans.contains { $0.scope == "number" && $0.range == (source as NSString).range(of: "123") })
        _ = try h.tokens(for: "<script>console.log(1)</script>", language: "html")
        XCTAssertEqual(try h.tokens(for: source, language: "swift"), spans)
        h.clearCache()
        XCTAssertEqual(try h.tokens(for: source, language: "swift"), spans)
    }

    func testEmbeddedLanguageAndScopeOrder() throws {
        let h = try SyntaxHighlighter()
        let code = "<script>let n = 1</script>"
        let spans = try h.tokens(for: code, language: "html")
        let js = try XCTUnwrap(spans.firstIndex { $0.scope == "language:javascript" })
        let number = try XCTUnwrap(spans.firstIndex { $0.scope == "number" })
        XCTAssertLessThan(js, number)
        XCTAssertEqual(NSIntersectionRange(spans[js].range, spans[number].range), spans[number].range)
    }

    func testConcurrentRenderingAndCacheRelease() throws {
        let h = try SyntaxHighlighter(maximumCachedLanguages: 2)
        let code = "let value = 1 // ok"
        let languages = ["swift", "ts", "javascript"]
        let expected = try languages.map { try h.tokens(for: code, language: $0) }
        DispatchQueue.concurrentPerform(iterations: 24) { iteration in
            if iteration.isMultiple(of: 5) { h.clearCache() }
            let id = iteration % languages.count
            XCTAssertEqual(try? h.tokens(for: code, language: languages[id]), expected[id])
        }
    }

    #if canImport(UIKit) || canImport(AppKit)
        func testAttributedStringKeepsOriginalTextAndFont() throws {
            let h = try SyntaxHighlighter()
            let source = "let s = \"<&>👋\" // comment"
            let font = HighlightFont.monospacedSystemFont(ofSize: 15, weight: .regular)
            let light = try h.attributedString(for: source, language: "swift", font: font)
            let dark = try h.attributedString(for: source, language: "swift", palette: .defaultDark, font: font)
            XCTAssertEqual(Array(light.string.utf8), Array(source.utf8))
            XCTAssertEqual(light.attribute(.font, at: 0, effectiveRange: nil) as? HighlightFont, font)
            XCTAssertNotEqual(light.attribute(.foregroundColor, at: light.length - 1, effectiveRange: nil) as? HighlightColor,
                              dark.attribute(.foregroundColor, at: dark.length - 1, effectiveRange: nil) as? HighlightColor)
        }
    #endif
}
