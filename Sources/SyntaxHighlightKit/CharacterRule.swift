import Foundation

/// Shared primitives for capture-free rules. Anything outside these exact
/// shapes retains ICU semantics. Offsets are UTF-16 throughout the scanner.
enum CharacterRule {
    case empty, lineEnd, escapedScalar, nonSpace
    case literal(UInt16, UInt16?)
    case punctuation
    case digits, whitespace
    case name(Head, Suffix)

    enum Head { case word, letter, identifier, dollar }
    enum Suffix { case none, colon, beforeColon, call, namespace }

    init?(_ pattern: String, insensitive: Bool) {
        switch pattern {
        case "(?=)": self = .empty
        case "$": self = .lineEnd
        case #"\\[\s\S]"#: self = .escapedScalar
        case #"\S"#: self = .nonSpace
        case #"[{}\[\],:]"#: self = .punctuation
        case "[0-9]+": self = .digits
        case #"\s+"#: self = .whitespace
        case "[a-zA-Z0-9_]+", "[A-Za-z0-9_]+":
            guard !insensitive else { return nil }
            self = .name(.word, .none)
        case "[a-zA-Z_][a-zA-Z0-9_]*", "[A-Za-z_][A-Za-z0-9_]*":
            guard !insensitive else { return nil }
            self = .name(.identifier, .none)
        case "[A-Za-z$_][0-9A-Za-z$_]*":
            guard !insensitive else { return nil }
            self = .name(.dollar, .none)
        case "[a-zA-Z][a-zA-Z0-9_]*", "[A-Za-z][A-Za-z0-9_]*":
            guard !insensitive else { return nil }
            self = .name(.letter, .none)
        case "[A-Za-z$_][0-9A-Za-z$_]*(?=:)":
            guard !insensitive else { return nil }
            self = .name(.dollar, .beforeColon)
        case "[A-Za-z$_][0-9A-Za-z$_]*:":
            guard !insensitive else { return nil }
            self = .name(.dollar, .colon)
        case #"[a-zA-Z_][a-zA-Z0-9_]*\s*\("#:
            guard !insensitive else { return nil }
            self = .name(.identifier, .call)
        case "[a-zA-Z][a-zA-Z0-9_]*::":
            guard !insensitive else { return nil }
            self = .name(.letter, .namespace)
        default:
            // Accept at most two literal ASCII punctuation marks. Reject
            // metacharacters, escaped letters, backreferences and quantifiers.
            guard pattern.utf8.count <= 4 else { return nil }
            var bytes = pattern.utf8.makeIterator()
            func read(_ byte: UInt8) -> UInt16? {
                if byte == 92 {
                    guard let escaped = bytes.next() else { return nil }
                    if escaped == 110 { return 10 }
                    guard #"/\.*+?()[]{}|^$-"#.utf8.contains(escaped) else { return nil }
                    return UInt16(escaped)
                }
                guard #"!@#%&'";,:<>/~=_-`"#.utf8.contains(byte) else { return nil }
                return UInt16(byte)
            }
            guard let byte = bytes.next(), let first = read(byte) else { return nil }
            if let next = bytes.next() {
                guard let second = read(next), bytes.next() == nil else { return nil }
                self = .literal(first, second)
            } else {
                self = .literal(first, nil)
            }
        }
    }

    @inline(__always)
    private func isLetter(_ c: UInt16) -> Bool { (97 ... 122).contains(c | 32) }

    @inline(__always)
    private func isWord(_ c: UInt16) -> Bool { c == 95 || isLetter(c) || (48 ... 57).contains(c) }

    @inline(__always)
    private func isSpace(_ c: UInt16) -> Bool {
        if c < 128 { return c == 32 || (9 ... 13).contains(c) }
        return UnicodeScalar(c)?.properties.isWhitespace == true
    }

    func find(in units: [UInt16], from start: Int, to end: Int) -> NSRange? {
        var i = start
        switch self {
        case .empty:
            return NSRange(location: i, length: 0)
        case .literal(let first, let second):
            if let second {
                while i + 1 < end {
                    if units[i] == first && units[i + 1] == second { return NSRange(location: i, length: 2) }
                    i += 1
                }
                return nil
            }
            while i < end && units[i] != first { i += 1 }
        case .lineEnd:
            while i < end {
                switch units[i] {
                case 10 where i > 0 && units[i - 1] == 13: break
                case 10, 11, 12, 13, 0x85, 0x2028, 0x2029: return NSRange(location: i, length: 0)
                default: break
                }
                i += 1
            }
            return NSRange(location: end, length: 0)
        case .escapedScalar:
            while i + 1 < end {
                if units[i] == 92 {
                    let pair = (0xd800 ... 0xdbff).contains(units[i + 1]) && i + 2 < end
                    return NSRange(location: i, length: pair ? 3 : 2)
                }
                i += 1
            }
            return nil
        case .nonSpace:
            while i < end {
                let c = units[i]
                if isSpace(c) {
                    i += 1
                } else {
                    return NSRange(location: i, length: (0xd800 ... 0xdbff).contains(c) && i + 1 < end ? 2 : 1)
                }
            }
            return nil
        case .punctuation:
            while i < end {
                switch units[i] {
                case 123, 125, 91, 93, 44, 58: return NSRange(location: i, length: 1)
                default: i += 1
                }
            }
            return nil
        case .digits:
            while i < end && !(48 ... 57).contains(units[i]) { i += 1 }
            let first = i
            while i < end && (48 ... 57).contains(units[i]) { i += 1 }
            return first < end ? NSRange(location: first, length: i - first) : nil
        case .whitespace:
            while i < end && !isSpace(units[i]) { i += 1 }
            let first = i
            while i < end && isSpace(units[i]) { i += 1 }
            return first < end ? NSRange(location: first, length: i - first) : nil
        case let .name(head, suffix):
            while i < end {
                let c = units[i]
                if !isLetter(c) && !(head != .letter && c == 95) &&
                    !(head == .word && (48 ... 57).contains(c)) && !(head == .dollar && c == 36) {
                    i += 1
                    continue
                }
                let first = i
                i += 1
                while i < end && (isWord(units[i]) || (head == .dollar && units[i] == 36)) { i += 1 }
                // All suffixes start outside the identifier alphabet. A failed
                // suffix cannot succeed at another position inside this name.
                switch suffix {
                case .none: break
                case .colon, .beforeColon:
                    guard i < end && units[i] == 58 else { continue }
                    if suffix == .colon { i += 1 }
                case .call:
                    while i < end && isSpace(units[i]) { i += 1 }
                    guard i < end && units[i] == 40 else { continue }
                    i += 1
                case .namespace:
                    guard i + 1 < end && units[i] == 58 && units[i + 1] == 58 else { continue }
                    i += 2
                }
                return NSRange(location: first, length: i - first)
            }
            return nil
        }
        return i < end ? NSRange(location: i, length: 1) : nil
    }
}
