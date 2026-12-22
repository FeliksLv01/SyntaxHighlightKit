import Foundation

// Each program is a constant emitted by the compiler. Only materialize the
// requested language. Positions, counts and optional-field masks use ULEB128.
struct Program {
    private let bytes: [UInt8]
    private var cursor = 0

    init(bytes: [UInt8]) { self.bytes = bytes }

    init(_ data: Data) throws {
        bytes = Array(try (data as NSData).decompressed(using: .zlib) as Data)
    }

    mutating func load() throws -> Grammar {
        let result = try grammar()
        guard cursor == bytes.count else { throw CocoaError(.fileReadCorruptFile) }
        return result
    }

    mutating func number() throws -> Int {
        var value = 0
        for shift in stride(from: 0, through: 28, by: 7) {
            guard cursor < bytes.count else { break }
            let byte = bytes[cursor]
            cursor += 1
            value |= Int(byte & 127) << shift
            if byte < 128 { return value }
        }
        throw CocoaError(.fileReadCorruptFile)
    }

    mutating func string() throws -> String {
        let size = try number()
        guard size <= bytes.count - cursor else { throw CocoaError(.fileReadCorruptFile) }
        defer { cursor += size }
        return String(decoding: bytes[cursor ..< cursor + size], as: UTF8.self)
    }

    mutating func value<T: RawRepresentable>(_ type: T.Type) throws -> T where T.RawValue == String {
        guard let result = try T(rawValue: string()) else { throw CocoaError(.fileReadCorruptFile) }
        return result
    }

    mutating func score() throws -> Double {
        guard let result = try Double(string()) else { throw CocoaError(.fileReadCorruptFile) }
        return result
    }

    mutating func requirements() throws -> [Int: [String]] {
        var result = [Int: [String]]()
        for _ in 0 ..< (try number()) {
            let key = try number()
            result[key] = try (0 ..< number()).map { _ in try string() }
        }
        return result
    }

    mutating func keywords() throws -> KeywordSet {
        let pattern = try number()
        let groups = try (0 ..< number()).map { _ in
            try (string(), score(), string())
        }
        return KeywordSet(pattern, groups)
    }
}
