import class Highlighter.Highlighter
import SyntaxHighlightKit
import UIKit
import XCTest

final class Compare: XCTestCase {
    func testBundledStyles() throws {
        let reference = try XCTUnwrap(Highlighter())
        let native = SyntaxHighlightKit.Highlighter()
        XCTAssertEqual(String(reflecting: type(of: reference)), "Highlighter.Highlighter")
        XCTAssertTrue(Set(reference.supportedLanguages()).isSubset(of: Set(native.supportedLanguages())))
        reference.ignoreIllegals = true
        native.ignoreIllegals = true
        XCTAssertEqual(Set(reference.availableThemes()), Set(native.availableThemes()))
        XCTAssertEqual(native.availableThemes().count, 249)
        let samples = [
            ("swift", "struct X { let a: Int = 42 // 👋\n func f() { print(\"Hello\") } }"),
            ("javascript", "const x = (a) => /a+/.test(a) ? true : null;"),
            ("python", "def price(i):\n    return f'USD {i + 2}'"),
            ("json", "{\"text\": \"你好\", \"ok\": true}"),
            ("diff", "@@ -1 +1 @@\n-old\n+new\n"),
            ("markdown", "# Heading\n\n**bold** and *italic* and `code`"),
            ("xml", "<span class=\"test\">hi</span>")
        ]
        var differences = [String: Set<String>]()
        var total = 0
        // Conflicting declarations in the pinned CSS. The reference merges
        // dictionaries in unspecified order. SyntaxHighlightKit keeps the last rule.
        let conflicts: [String: (UInt32, UInt32)] = [
            "googlecode": (0x000088, 0x660066),
            "gradient-dark": (0xc5fe00, 0xe7ff9f),
            "gradient-light": (0x7f0096, 0x296562),
            "magula": (0x005500, 0x011993),
            "rose-pine-dawn": (0x56949f, 0x907aa9),
            "rose-pine-moon": (0x9ccfd8, 0xc4a7e7),
            "rose-pine": (0x9ccfd8, 0xc4a7e7),
            "tokyo-night-dark": (0x7dcfff, 0xbb9af7),
            "tokyo-night-light": (0x0f4b6e, 0x5a4a78),
            "tomorrow-night": (0xffcc66, 0x6699cc)
        ]
        func rgb(_ value: UInt32, alpha: CGFloat = 1) -> UIColor {
            UIColor(red: CGFloat(value >> 16) / 255, green: CGFloat(value >> 8 & 255) / 255,
                    blue: CGFloat(value & 255) / 255, alpha: alpha)
        }
        var changedSamples = 0
        for name in native.availableThemes() {
            XCTAssertTrue(reference.setTheme(name, withFont: "Courier", ofSize: 15))
            XCTAssertTrue(native.setTheme(name, withFont: "Courier", ofSize: 15))
            XCTAssertEqual(reference.theme.themeBackgroundColour, native.theme.themeBackgroundColour, name)
            for (language, code) in samples {
                let a = try XCTUnwrap(reference.highlight(code, as: language))
                let b = try XCTUnwrap(native.highlight(code, as: language))
                XCTAssertTrue(a.string.utf8.elementsEqual(b.string.utf8))
                guard a.length == b.length else { continue }
                total += 1
                var changed = false
                for i in 0 ..< a.length {
                    let x = a.attributes(at: i, effectiveRange: nil)
                    let y = b.attributes(at: i, effectiveRange: nil)
                    XCTAssertEqual(x[.backgroundColor] as? UIColor, y[.backgroundColor] as? UIColor, name)
                    let old = x[.foregroundColor] as? UIColor
                    let new = y[.foregroundColor] as? UIColor
                    if old != new {
                        changed = true
                        differences[name, default: []].insert(language + "-color")
                        if name == "1c-light" && language == "xml" {
                            XCTAssertEqual(old, .gray)
                            XCTAssertEqual(new, rgb(0x444444, alpha: 170 / 255))
                        } else {
                            let pair = try XCTUnwrap(conflicts[name], name)
                            XCTAssertEqual(old, rgb(pair.0), name)
                            XCTAssertEqual(new, rgb(pair.1), name)
                        }
                    }
                    let oldTraits = (x[.font] as? UIFont)?.fontDescriptor.symbolicTraits
                    let newTraits = (y[.font] as? UIFont)?.fontDescriptor.symbolicTraits
                    if oldTraits != newTraits {
                        changed = true
                        differences[name, default: []].insert(language + "-font")
                        XCTAssertTrue(name == "idea" || name == "shades-of-purple", name)
                        XCTAssertEqual(oldTraits?.contains(.traitBold), name == "idea")
                        XCTAssertEqual(newTraits?.contains(.traitBold), name == "shades-of-purple")
                        XCTAssertEqual(oldTraits?.subtracting(.traitBold), newTraits?.subtracting(.traitBold))
                    }
                }
                if changed { changedSamples += 1 }
            }
        }
        XCTAssertEqual(total, 249 * samples.count)
        print("SAMPLES differing", changedSamples)
        print("PALETTES checked", total, "themes with differences", differences.count)
        for key in differences.keys.sorted() { print("MISMATCH", key, differences[key]!.sorted()) }
        for preset in ["github", "xcode", "monokai", "dracula", "default-light", "default-dark"] {
            XCTAssertNil(differences[preset], preset)
        }
    }
}
