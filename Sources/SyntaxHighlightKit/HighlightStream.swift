import Foundation

struct AppendBarriers {
    private struct Bound {
        let remaining: Int
        let mask: [Bool]
    }

    private let bounds: [Bound]
    private let embedded, balanced, quotedKey, separated: Bool

    init(_ plan: [String]) {
        separated = plan.contains("separated")
        embedded = plan.contains("embedded")
        balanced = plan.contains("balanced")
        quotedKey = plan.contains("quotedKey")
        bounds = plan.compactMap { line in
            guard let colon = line.firstIndex(of: ":"), let count = Int(line[..<colon]) else { return nil }
            var mask = [Bool](repeating: false, count: 128)
            for c in line[line.index(after: colon)...].utf8 { mask[Int(c)] = true }
            return Bound(remaining: count, mask: mask)
        }
    }

    // Leave a margin for EOF assertions, CRLF and a supplementary scalar.
    func limit(in units: [UInt16]) -> Int {
        let end = units.count - 3
        guard end > 0, !bounds.isEmpty else { return 0 }
        if embedded && units.contains(where: { $0 == 60 || $0 == 96 }) { return 0 }
        var limit = end
        for bound in bounds {
            var remaining = bound.remaining
            var i = end
            while i > 0 {
                i -= 1
                let c = Int(units[i])
                if c < 128 && bound.mask[c] {
                    if remaining == 0 { break }
                    remaining -= 1
                }
            }
            limit = min(limit, i)
            if limit == 0 { return 0 }
        }
        if separated || quotedKey {
            // Either a single internal whitespace run can cross LF, or only
            // the trailing space after a quoted JSON key can cross it.
            var i = end
            if separated {
                while i > 0 && units[i - 1] != 10 { i -= 1 }
            }
            while i > 0 && UnicodeScalar(units[i - 1])?.properties.isWhitespace == true { i -= 1 }
            while i > 0 && units[i - 1] != 10 { i -= 1 }
            limit = min(limit, i)
        }
        if balanced {
            // The JS declaration rule balances raw parentheses, even inside
            // literal text. Include an unmatched opening or the last complete
            // list and all preceding text up to the previous parenthesis.
            var depth = 0
            var start = 0
            var previous = 0
            for i in 0 ..< end {
                if units[i] == 40 {
                    if depth == 0 { start = previous }
                    depth += 1
                } else if units[i] == 41 {
                    if depth > 0 { depth -= 1 } else { start = i }
                    previous = i
                }
            }
            limit = min(limit, start)
        }
        return limit
    }
}

/// One append-only code block. Use from one serial context. Each append
/// returns a snapshot for the entire prefix. Finishing rechecks it and resets.
public final class HighlightStream {
    private let highlighter: SyntaxHighlighter
    private let language: String
    private let strict: Bool
    private(set) var source = ""
    private var units = [UInt16]()
    private(set) var checkpoint = 0
    private var stable = [HighlightToken]()
    #if canImport(UIKit) || canImport(AppKit)
        var rendering: StreamRendering?
    #endif

    public init(highlighter: SyntaxHighlighter, language: String, ignoreIllegals: Bool = true) {
        self.highlighter = highlighter
        self.language = language
        strict = !ignoreIllegals
    }

    public func append(_ chunk: String) throws -> [HighlightToken] {
        let previousEnd = source.endIndex
        let previousUnitCount = units.count
        source.append(chunk)
        units.append(contentsOf: chunk.utf16)
        do {
            let delta = try highlighter.scanAppend(source, units: units, language: language, from: checkpoint, strict: strict)
            #if canImport(UIKit) || canImport(AppKit)
                rendering = nil
            #endif
            let result = stable + delta.tokens
            stable.append(contentsOf: delta.tokens.prefix { NSMaxRange($0.range) <= delta.checkpoint })
            checkpoint = delta.checkpoint
            return result
        } catch ScanError.illegal {
            checkpoint = 0
            stable.removeAll(keepingCapacity: false)
            #if canImport(UIKit) || canImport(AppKit)
                rendering = nil
            #endif
            return []
        } catch {
            source.removeSubrange(previousEnd...)
            units.removeSubrange(previousUnitCount...)
            throw error
        }
    }

    public func finish() throws -> [HighlightToken] {
        let final = try highlighter.tokens(for: source, language: language, ignoreIllegals: !strict)
        reset()
        return final
    }

    private func reset() {
        source = ""
        units.removeAll(keepingCapacity: false)
        checkpoint = 0
        stable.removeAll(keepingCapacity: false)
        #if canImport(UIKit) || canImport(AppKit)
            rendering = nil
        #endif
    }
}
