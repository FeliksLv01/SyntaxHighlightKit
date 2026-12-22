import SyntaxHighlightKit
import XCTest
#if canImport(UIKit)
    import UIKit
#endif

final class ThemeTests: XCTestCase {
    func testNames() {
        XCTAssertEqual(HighlightPalette.allCases.count, 249)
        for palette in HighlightPalette.allCases {
            XCTAssertEqual(HighlightPalette(rawValue: palette.rawValue), palette)
        }
        XCTAssertEqual(HighlightPalette(rawValue: "atom-one-dark"), .atomOneDark)
        XCTAssertEqual(HighlightPalette(rawValue: "default-light"), .defaultLight)
        XCTAssertNil(HighlightPalette(rawValue: "../xcode"))
    }

    #if canImport(UIKit)
        func testTypedAndNamedThemesRenderIdentically() throws {
            let h: Highlighter = Highlighter()
            var changes = [String]()
            h.themeChanged = { changes.append($0.name) }
            h.setTheme(.github)
            XCTAssertEqual(h.theme.name, "github")
            let code = "let price = 42"
            h.setTheme(.githubDark, withFont: "Courier", ofSize: 17)
            let typed = try XCTUnwrap(h.highlight(code, as: "swift"))
            XCTAssertEqual(h.theme.fontSize, 17)
            XCTAssertTrue(h.setTheme("github-dark", withFont: "Courier", ofSize: 17))
            let named = try XCTUnwrap(h.highlight(code, as: "swift"))
            XCTAssertTrue(typed.isEqual(to: named))
            XCTAssertEqual(changes, ["github", "github-dark", "github-dark"])
        }

        func testChangeAndFailure() throws {
            let h = Highlighter()
            var changes = [String]()
            h.themeChanged = { changes.append($0.name) }
            XCTAssertFalse(h.ignoreIllegals)
            XCTAssertEqual(h.theme.name, "default-light")
            XCTAssertEqual(h.supportedLanguages(), try NativeHighlighter().languages)
            XCTAssertTrue(h.setTheme("github", withFont: "Courier", ofSize: 17))
            let before = h.theme
            XCTAssertFalse(h.setTheme("unknown"))
            XCTAssertTrue(h.theme === before)
            XCTAssertEqual(changes, ["github"])
            XCTAssertEqual(h.theme.fontSize, 17)
            XCTAssertEqual(h.theme.themeBackgroundColour, HighlightPalette.github.backgroundColor)
            XCTAssertNil(h.highlight("test", as: "not-a-language"))
            h.ignoreIllegals = true
            for name in ["github", "xcode", "monokai", "dracula"] {
                XCTAssertTrue(h.availableThemes().contains(name))
                XCTAssertTrue(h.setTheme(name))
                let code = "let name = \"你好 👋\""
                XCTAssertEqual(h.highlight(code, as: "swift")?.string, code)
            }
        }

        func testAllPalettesRepaintCommittedPrefixes() throws {
            let engine = try NativeHighlighter()
            let stream = HighlightStream(engine: engine, language: "swift")
            let code = String(repeating: "let x = 1 // hello\n", count: 6)
            let original = try stream.appendAttributedString(code)
            for palette in HighlightPalette.allCases {
                let full = try engine.attributedString(for: code, language: "swift", palette: palette)
                XCTAssertTrue(try stream.appendAttributedString("", palette: palette).isEqual(to: full), palette.rawValue)
            }
            XCTAssertTrue(try engine.attributedString(for: code, language: "swift").isEqual(to: original))
        }

        func testNumberingAndAutodetect() throws {
            let h = Highlighter()
            var numbers = LineNumberData()
            XCTAssertEqual(h.highlight("a", as: "swift", lineNumbering: numbers)?.string, "1  a\n")
            numbers.minWidth = 0
            numbers.numberStart = -1
            numbers.separator = ""
            XCTAssertEqual(h.highlight("a", as: "swift", lineNumbering: numbers)?.string, "01  a\n")
            numbers.minWidth = 3
            numbers.numberStart = 8
            numbers.separator = "|"
            XCTAssertEqual(h.highlight("👋\nβ", as: "swift", lineNumbering: numbers)?.string, "008|👋\n009|β\n")
            let json = "{\"count\": true}"
            let automatic = try XCTUnwrap(h.highlight(json))
            XCTAssertEqual(automatic.string, json)
            XCTAssertTrue(automatic.isEqual(to: try XCTUnwrap(h.highlight(json, as: "json"))))
            XCTAssertNil(h.highlight(json, as: "unknown-language"))
        }
    #endif
}
