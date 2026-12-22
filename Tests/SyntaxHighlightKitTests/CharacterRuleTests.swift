import Foundation
import XCTest
@testable import SyntaxHighlightKit

final class CharacterRuleTests: XCTestCase {
    func testSharedRulesAgainstICU() throws {
        let engine = try NativeHighlighter()
        let samples = [
            "",
            "foo: 1, $value: text, name::item, call  (x) this_is_a_name( a b c1 :: A::)",
            " foo123 _1 É_x2 订单 ___ $42 π́ ßſK \t+3.14",
            "\u{0b}x\u{0c}y\r\n\nz\r \u{85}\u{2028}\u{2029}\u{00a0}\u{3000}",
            "a// *//* !@#$%^&*(){}[]{ }\"\"''<><>=-+|?~\\n \\👨🏾‍💻\\\r\\\n,;:.\n\\",
            String(decoding: (0 ..< 128).map(UInt8.init), as: UTF8.self)
        ]
        var visited = Set<String>()
        var languages = 0, count = 0, total = 0
        for name in engine.languages {
            let grammar = try engine.grammar(name)
            var supported = false
            for (i, pattern) in grammar.patterns.enumerated() {
                total += 1
                guard let scanner = grammar.characterRules[i] else { continue }
                count += 1
                supported = true
                guard visited.insert("\(grammar.insensitive):\(pattern)").inserted else { continue }
                let re = try grammar.regex(i)
                XCTAssertEqual(re.numberOfCaptureGroups, 0, pattern)
                for source in samples {
                    let units = Array(source.utf16)
                    for start in 0 ... units.count {
                        if start < units.count, (0xdc00 ... 0xdfff).contains(units[start]) { continue }
                        let range = NSRange(location: start, length: units.count - start)
                        let expected = re.firstMatch(in: source, options: [.withTransparentBounds, .withoutAnchoringBounds], range: range)?.range
                        let actual = scanner.find(in: units, from: start, to: units.count)
                        if expected != actual {
                            XCTFail("\(name) \(pattern.debugDescription) at \(start) expected \(String(describing: expected)), found \(String(describing: actual))")
                            break
                        }
                    }
                }
            }
            if supported { languages += 1 }
        }
        print("SCANNERS \(count)/\(total) across \(languages) languages")
        let baseline = try TestBaseline.load(engine.version)
        XCTAssertEqual(total, baseline.patterns)
        XCTAssertEqual(count, baseline.fastPatterns)
        XCTAssertEqual(languages, baseline.fastLanguages)
    }
}
