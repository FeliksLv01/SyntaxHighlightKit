import Foundation
import XCTest
#if canImport(UIKit)
    import UIKit
#endif
@testable import SyntaxHighlightKit

final class StreamingTests: XCTestCase {
    private let common = Set("swift python javascript typescript java kotlin go sql json bash".split(separator: " ").map(String.init))

    private func compare(_ code: String, _ language: String, step: Int, engine: SyntaxHighlighter, strict: Bool = false) throws -> Int {
        let stream = HighlightStream(highlighter: engine, language: language, ignoreIllegals: !strict)
        var input = ""
        var n = 0
        var i = code.startIndex
        while i < code.endIndex {
            let j = code.index(i, offsetBy: step, limitedBy: code.endIndex) ?? code.endIndex
            let chunk = String(code[i ..< j])
            input += chunk
            let actual = try stream.append(chunk)
            let expected = try engine.tokens(for: input, language: language, ignoreIllegals: !strict)
            if actual != expected {
                XCTFail("\(language) at \(input.utf16.count), checkpoint \(stream.checkpoint), \(input.suffix(70).debugDescription)")
                break
            }
            i = j
            n += 1
        }
        XCTAssertEqual(try stream.finish(), try engine.tokens(for: input, language: language, ignoreIllegals: !strict))
        XCTAssertEqual(stream.checkpoint, 0)
        XCTAssertTrue(stream.source.isEmpty)
        return n
    }

    func testIncrementalUpstream() throws {
        guard let path = ProcessInfo.processInfo.environment["NATIVE_FIXTURES"] else {
            throw XCTSkip("Set NATIVE_FIXTURES to check upstream prefixes")
        }
        struct Input: Decodable { let code, language: String }
        let inputs = try JSONDecoder().decode([Input].self, from: Data(contentsOf: URL(fileURLWithPath: path)))
        let engine = try SyntaxHighlighter()
        var n = 0, count = 0
        for item in inputs where common.contains(item.language) {
            n += try compare(item.code, item.language, step: 3, engine: engine)
            count += 1
        }
        print("STREAM", count, n)
    }

    func testChunkBoundaries() throws {
        let engine = try SyntaxHighlighter(maximumCachedLanguages: 1)
        let examples = [
            ("swift", "func f() {\r\n let s = \"👩🏽‍💻e\u{301}\"\n /* a /* b */ c */ foo \n (x: 1)\n}\n"),
            ("javascript", "foo();foo();const a = (x, y = (a) => 2) \n => x; let b = <Title>x</Title>;"),
            ("typescript", "f(); g(); function a(x: number) { return \u{60}\u{24}{x}\u{60}; }"),
            ("bash", "echo hi\ncat <<EOF\n$x\nEOF\necho 'ok'"),
            ("json", "{\"k\" \n \t : 12, \"n\": [true, 2], bad: 2}"),
            ("python", "x=2\nclass A \n (Foo):\n  x = '''open\nline\n'''\n"),
            ("java", "class A { /* c */ List<String> a = new ArrayList<>(); }"),
            ("go", "func (t T) \n method(x int) { println(x) }"),
            ("sql", "select * from t where a = '中文'; -- c\nselect max(1);"),
            ("kotlin", "class A { fun f() = \"hi $name\" }"),
            ("markdown", "[one](https://example.com)\n\n**bold**"),
            ("unknown", "abc\nxyz")
        ]
        for (language, source) in examples {
            for strict in [false, true] {
                _ = try compare(String(repeating: source, count: 3), language, step: 1, engine: engine, strict: strict)
            }
        }
        for name in common { XCTAssertNotNil(try engine.grammar(name).barriers, name) }
        XCTAssertNil(try engine.grammar("markdown").barriers)
    }

    func testReuseEvictionAndFinish() throws {
        let engine = try SyntaxHighlighter()
        let stream = HighlightStream(highlighter: engine, language: "swift")
        let text = String(repeating: "let a = 22 // hi\n", count: 8)
        _ = try stream.append(text)
        XCTAssertGreaterThan(stream.checkpoint, 0)
        engine.clearCache()
        XCTAssertEqual(try stream.append(""), try engine.tokens(for: text, language: "swift"))
        XCTAssertEqual(try stream.append("foo("), try engine.tokens(for: text + "foo(", language: "swift"))
        XCTAssertEqual(try stream.finish(), try engine.tokens(for: text + "foo(", language: "swift"))
        XCTAssertEqual(try stream.append("let b = 2"), try engine.tokens(for: "let b = 2", language: "swift"))
    }

    #if canImport(UIKit) || canImport(AppKit)
        func testRenderingSnapshotsAndStyleChanges() throws {
            let h = try SyntaxHighlighter()
            let stream = HighlightStream(highlighter: h, language: "swift")
            let text = String(repeating: "let x = 3; foo() // hello\n", count: 10)
            let first = try stream.appendAttributedString(text)
            let second = try stream.appendAttributedString("print(")
            XCTAssertTrue(first.isEqual(to: try h.attributedString(for: text, language: "swift")))
            let font = HighlightFont.monospacedSystemFont(ofSize: 18, weight: .medium)
            let dark = try stream.appendAttributedString("x)", palette: .defaultDark, font: font)
            XCTAssertTrue(second.isEqual(to: try h.attributedString(for: text + "print(", language: "swift")))
            XCTAssertTrue(dark.isEqual(to: try h.attributedString(for: text + "print(x)", language: "swift",
                                                                  palette: .defaultDark, font: font)))
            _ = try stream.append("\n")
            let mixed = try stream.appendAttributedString("let y = 42")
            XCTAssertTrue(mixed.isEqual(to: try h.attributedString(for: text + "print(x)\nlet y = 42", language: "swift")))
            _ = try stream.finish()
            let strict = HighlightStream(highlighter: h, language: "json", ignoreIllegals: false)
            let partial = "{\"a\": [1, 2, 3, 4, 5], \"b\": true,"
            _ = try strict.appendAttributedString(partial)
            let invalid = try strict.appendAttributedString("bad: 4}")
            XCTAssertTrue(invalid.isEqual(to: try h.attributedString(for: partial + "bad: 4}", language: "json", ignoreIllegals: false)))
        }
    #endif
}
