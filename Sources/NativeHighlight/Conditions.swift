import Foundation

struct LinkPositions {
    let end: Int
    var last: [Action: Int] = [:]
}

extension ScannerSession {
    func delimiter(_ mode: Mode, _ match: Match) -> String? {
        guard mode.endAction != nil else { return nil }
        let first = match.group(1) ?? (mode.beginAction == .phpDelimiter ? match.group(2) : nil)
        return first.map { text.substring(with: $0) }
    }

    func acceptsEnd(_ mode: Mode, _ frame: Frame, _ match: Match) -> Bool {
        guard let action = mode.endAction else { return true }
        guard let group = match.group(1), let delimiter = frame.delimiter else { return false }
        if action == .fence { return group.length >= delimiter.utf16.count }
        return text.substring(with: group) == delimiter
    }

    private static let tagSuffix = try! NSRegularExpression(pattern: #"^\s*(?:=|extends\s+)"#)
    private static let linkScheme = try! NSRegularExpression(pattern: #"(?:(?:data|javascript|mailto):|[A-Za-z][A-Za-z0-9+.-]*://)"#)
    private static let nodePrefix = try! NSRegularExpression(pattern: #"(?:^[ \t]*|[-?:][ \t]+|[\[{,][ \t]*|(?:^|\s)!\S*[ \t]+)$"#)

    private func char(_ offset: Int) -> unichar {
        guard offset >= 0 && offset < text.length else { return 0 }
        return text.character(at: offset)
    }

    private func isWord(_ c: unichar) -> Bool {
        (48 ... 57).contains(c) || (65 ... 90).contains(c) || (97 ... 122).contains(c) || c == 95
    }

    func accepts(_ action: Action?, _ match: Match) -> Bool {
        guard let action else { return true }
        let start = match.start
        let before = char(start - 1)
        switch action {
        case .notAfterDot:
            return before != 46
        case .firstLine:
            return start == 0
        case .shellComment:
            return start == 0 || UnicodeScalar(before).map(CharacterSet.whitespacesAndNewlines.contains) == true
        case .gcode:
            return start == 0 || before == 95 || (48 ... 57).contains(before)
        case .ini:
            return !isWord(before) && before != 46 &&
                !(char(match.end) == 46 && (48 ... 57).contains(char(match.end + 1)))
        case .symbol:
            return grammar.symbols?.contains(text.substring(with: match.range)) == true
        case .yamlNode:
            var first = start
            while first > max(start - 128, 0) && char(first - 1) != 10 { first -= 1 }
            return Self.nodePrefix.firstMatch(in: source, range: NSRange(location: first, length: start - first)) != nil
        case .yamlKey:
            let lookback = 1026 - match.range.length
            if start < lookback { return true }
            for i in (start - lookback) ..< start {
                let c = char(i)
                if !isWord(c) && ![42, 64, 32, 58, 40, 41, 46, 47, 45].contains(c) { return true }
            }
            return false
        case .jsx:
            let tail = NSRange(location: match.end, length: text.length - match.end)
            switch char(match.end) {
            case 60, 44, 91: return false
            case 62:
                let tag = "</" + text.substring(with: match.range).dropFirst()
                return text.range(of: tag, options: .literal, range: tail).location != NSNotFound
            default:
                return Self.tagSuffix.firstMatch(in: source, options: .anchored, range: tail) == nil
            }
        case .reference, .relative, .absolute, .any:
            if (links?.end ?? 0) <= start { links = scanLinks(from: start) }
            return (links?.last[action] ?? -1) >= start + (action == .any ? 1 : 2)
        case .delimiter, .phpDelimiter, .fence:
            return true
        }
    }

    // A line with many unmatched '[' characters should only be scanned once.
    private func scanLinks(from start: Int) -> LinkPositions {
        var pending = [Action: Int]()
        var last = [Action: Int]()
        var i = start
        while i < text.length && ![10, 13, 0x2028, 0x2029].contains(char(i)) {
            if char(i) == 93 {
                last[.reference] = pending[.reference]
                if char(i + 1) == 91 { pending[.reference] = i }
                if char(i + 1) == 40 {
                    pending[.any] = i
                    let tail = NSRange(location: i + 2, length: text.length - i - 2)
                    if Self.linkScheme.firstMatch(in: source, options: .anchored, range: tail) != nil { pending[.absolute] = i }
                    if [46, 47, 63, 38, 35].contains(char(i + 2)) { pending[.relative] = i }
                }
            } else if char(i) == 41 {
                for kind in [Action.any, .absolute, .relative] { last[kind] = pending[kind] }
            }
            i += 1
        }
        return LinkPositions(end: i, last: last)
    }
}
