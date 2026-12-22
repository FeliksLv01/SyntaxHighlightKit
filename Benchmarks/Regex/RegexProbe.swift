import Foundation

@available(iOS 16.0, macOS 13.0, *)
enum RegexProbe {
    struct Input: Decodable {
        struct Table: Decodable {
            let insensitive: Bool
            let patterns: [String]
        }

        struct Trace: Decodable {
            let lang, text: String
            let lines: Int
            let searches: [[Int]]
        }

        let tables: [String: Table]
        let traces: [Trace]
    }

    struct Query {
        let icu: NSRegularExpression
        let swift: Regex<AnyRegexOutput>
        let suffix: Substring
        let bounds: NSRange
    }

    static func compile(_ pattern: String, insensitive: Bool) throws -> Regex<AnyRegexOutput> {
        // Undo the exporter's expansion of JS ASCII boundaries for the Swift dialect.
        let w = "[a-zA-Z0-9_]"
        let boundary = "(?:(?<!\(w))(?=\(w))|(?<=\(w))(?!\(w)))"
        let swift = pattern.replacingOccurrences(of: "(?!" + boundary + ")", with: #"\B"#)
            .replacingOccurrences(of: boundary, with: #"\b"#)
            // Exported Swift keywords have an ASCII word character ahead.
            .replacingOccurrences(of: "(?<!\(w))", with: #"\b"#)
            // The compatibility character U+F900 is rejected as a lower bound.
            .replacingOccurrences(of: #"\uF900-\uFD3D"#, with: #"[\uF8FF-\uFD3D--[\uF8FF]]"#)
        return try Regex(swift).anchorsMatchLineEndings().ignoresCase(insensitive)
            .matchingSemantics(.unicodeScalar).asciiOnlyWordCharacters()
    }

    static func measure(_ block: () throws -> Int) rethrows -> (Double, Int) {
        let start = DispatchTime.now().uptimeNanoseconds
        let result = try block()
        return (Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6, result)
    }

    static func run(_ url: URL) throws {
        let input = try JSONDecoder().decode(Input.self, from: Data(contentsOf: url))
        var total = 0, failed = 0, complete = 0
        for (name, table) in input.tables.sorted(by: { $0.key < $1.key }) {
            let before = failed
            for pattern in table.patterns {
                total += 1
                do { _ = try compile(pattern, insensitive: table.insensitive) }
                catch { failed += 1 }
            }
            if failed == before { complete += 1 }
            else { print("UNSUPPORTED", name, failed - before, table.patterns.count) }
        }
        print("COVER", total, failed, complete, input.tables.count)
        fflush(stdout)
        for trace in input.traces {
            let text = trace.text
            let table = input.tables[trace.lang]!
            let options: NSRegularExpression.Options = table.insensitive ? [.anchorsMatchLines, .caseInsensitive] : [.anchorsMatchLines]
            let icu = try table.patterns.map { try NSRegularExpression(pattern: $0, options: options) }
            let swift = table.patterns.map { try? compile($0, insensitive: table.insensitive) }
            let search: NSRegularExpression.MatchingOptions = [.withTransparentBounds, .withoutAnchoringBounds]
            var queries = [Query]()
            var different = 0, unsupported = 0
            for pair in trace.searches {
                guard let rx = swift[pair[0]] else { unsupported += 1; continue }
                let bounds = NSRange(location: pair[1], length: text.utf16.count - pair[1])
                let suffix = text[String.Index(utf16Offset: pair[1], in: text)...]
                let ns = icu[pair[0]]
                let expected = ns.firstMatch(in: text, options: search, range: bounds).flatMap { Range($0.range, in: text) }
                let found = try rx.firstMatch(in: suffix)?.range
                if expected != found { different += 1; continue }
                queries.append(Query(icu: ns, swift: rx, suffix: suffix, bounds: bounds))
            }

            // Both sides use cached patterns, prepared search bounds and a live
            // hit count. No UTF-16 conversion, captures or UI work is timed.
            func foundation() -> Int {
                var hits = 0
                for q in queries {
                    if q.icu.firstMatch(in: text, options: search, range: q.bounds) != nil { hits += 1 }
                }
                return hits
            }
            func native() throws -> Int {
                var hits = 0
                for q in queries {
                    if try q.swift.firstMatch(in: q.suffix) != nil { hits += 1 }
                }
                return hits
            }
            for i in 1 ... 3 {
                let a, b: (Double, Int)
                if i == 2 {
                    b = try measure(native)
                    a = measure(foundation)
                } else {
                    a = measure(foundation)
                    b = try measure(native)
                }
                print("REGEX", trace.lang, trace.lines, i, queries.count, unsupported, different, a.0, b.0, a.1, b.1)
                fflush(stdout)
            }
        }
    }
}
