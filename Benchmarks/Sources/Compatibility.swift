import UIKit
import class Highlighter.Highlighter
import SyntaxHighlightKit

private struct Item: Decodable {
    struct Expected: Decodable {
        let scope: String
        let location, length: Int
    }
    let illegal: Bool
    let name, language, code: String
    let tokens: [Expected]
}

func compatibility() {
    let data = try! Data(contentsOf: Bundle.main.url(forResource: "fixtures", withExtension: "json")!)
    let cases = try! JSONDecoder().decode([Item].self, from: data)
    let h = try! NativeHighlighter()
    let js = Highlighter()!
    js.ignoreIllegals = ProcessInfo.processInfo.environment["IGNORE_ILLEGAL"] == "1"
    let font = UIFont(name: "Courier", size: 15)!
    var failed = 0
    for item in cases {
        autoreleasepool {
            let tokens = try! h.tokens(for: item.code, language: item.language, ignoreIllegals: js.ignoreIllegals)
            let expected = !js.ignoreIllegals && item.illegal ? [] : item.tokens
            let same = tokens.count == expected.count && zip(tokens, expected).allSatisfy {
                $0.scope == $1.scope && $0.range.location == $1.location && $0.range.length == $1.length
            }
            if !same { failed += 1; print("DIFF", item.name) }
        }
    }
    print("COMPAT", cases.count, failed)
    for palette in [HighlightPalette.defaultLight, .defaultDark] {
        let theme = palette == .defaultLight ? "default-light" : "default-dark"
        precondition(js.setTheme(theme, withFont: "Courier", ofSize: 15))
        var comparable = 0, unavailable = 0, changed = 0, differing = 0, units = 0, mismatched = 0
        for item in cases {
            autoreleasepool {
                let a = try! h.attributedString(for: item.code, language: item.language, ignoreIllegals: js.ignoreIllegals, palette: palette, font: font)
                precondition(a.string.utf8.elementsEqual(item.code.utf8))
                guard let b = js.highlight(item.code, as: item.language) else {
                    print("UNAVAILABLE", theme, item.name)
                    unavailable += 1
                    return
                }
                guard b.string.utf8.elementsEqual(item.code.utf8) else {
                    print("CHANGED", theme, item.name)
                    changed += 1
                    return
                }
                comparable += 1
                units += a.length
                var count = 0
                for i in 0 ..< a.length {
                    let x = a.attribute(.foregroundColor, at: i, effectiveRange: nil) as? UIColor
                    let y = b.attribute(.foregroundColor, at: i, effectiveRange: nil) as? UIColor
                    if x != y {
                        if count == 0 { print("FIRST", theme, item.name, i, String(describing: x), String(describing: y)) }
                        count += 1
                    }
                }
                if count > 0 {
                    print("MISMATCH", theme, item.name, count, a.length)
                    differing += 1
                    mismatched += count
                }
            }
        }
        print("CORPUS", theme, comparable, unavailable, changed, differing, units, mismatched)
        for (language, _) in fixtures {
            let code = sample(language, 20, 22)
            let a = try! h.attributedString(for: code, language: language, ignoreIllegals: js.ignoreIllegals, palette: palette, font: font)
            let b = js.highlight(code, as: language)!
            precondition(a.string == code && b.string == code)
            let differences = (0 ..< a.length).filter {
                let x = a.attribute(.foregroundColor, at: $0, effectiveRange: nil) as? UIColor
                let y = b.attribute(.foregroundColor, at: $0, effectiveRange: nil) as? UIColor
                return x != y
            }
            print("COLOR", theme, language, a.length, differences.count)
        }
    }
    fflush(stdout)
}
