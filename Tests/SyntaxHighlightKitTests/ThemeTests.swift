import SyntaxHighlightKit
import XCTest
#if canImport(UIKit)
    import UIKit
#elseif canImport(AppKit)
    import AppKit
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

    #if canImport(UIKit) || canImport(AppKit)
        func testTypedAndNamedThemesRenderIdentically() throws {
            let highlighter = try SyntaxHighlighter()
            let code = "let price = 42"
            let font = HighlightFont(name: "Courier", size: 17) ?? .monospacedSystemFont(ofSize: 17, weight: .regular)
            let typed = try highlighter.attributedString(for: code, language: "swift", palette: .githubDark, font: font)
            let namedPalette = try XCTUnwrap(HighlightPalette(rawValue: "github-dark"))
            let named = try highlighter.attributedString(for: code, language: "swift", palette: namedPalette, font: font)
            XCTAssertTrue(typed.isEqual(to: named))
            XCTAssertNotEqual(HighlightPalette.github.backgroundColor, HighlightPalette.githubDark.backgroundColor)
        }

        func testAllPalettesRepaintCommittedPrefixes() throws {
            let highlighter = try SyntaxHighlighter()
            let stream = highlighter.makeStream(language: "swift")
            let code = String(repeating: "let x = 1 // hello\n", count: 6)
            let original = try stream.appendAttributedString(code)
            for palette in HighlightPalette.allCases {
                let full = try highlighter.attributedString(for: code, language: "swift", palette: palette)
                XCTAssertTrue(try stream.appendAttributedString("", palette: palette).isEqual(to: full), palette.rawValue)
            }
            XCTAssertTrue(try highlighter.attributedString(for: code, language: "swift").isEqual(to: original))
        }

        func testAutodetectAttributedString() throws {
            let highlighter = try SyntaxHighlighter()
            let json = "{\"count\": true}"
            let automatic = try highlighter.attributedString(for: json)
            XCTAssertEqual(automatic.string, json)
            XCTAssertTrue(automatic.isEqual(to: try highlighter.attributedString(for: json, language: "json")))
            XCTAssertEqual(try highlighter.attributedString(for: json, language: "unknown-language").string, json)
        }
    #endif
}
