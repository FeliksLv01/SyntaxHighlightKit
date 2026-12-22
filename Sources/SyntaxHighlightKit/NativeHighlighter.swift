import Foundation

/// One nonempty UTF-16 range in the input. Outer scopes precede their children.
public struct HighlightToken: Equatable, Sendable {
    public let scope: String
    public let range: NSRange
}

/// Reuse one instance to share compiled grammar tables. Calls on one instance are serialized.
public final class NativeHighlighter: @unchecked Sendable {
    private let registry: Registry
    private let canonicalNames: Set<String>
    private let limit: Int
    private let lock = NSLock()
    private var cache: [String: (value: Grammar, use: UInt64)] = [:]
    private var clock: UInt64 = 0

    public init(maximumCachedLanguages: Int = 12) throws {
        registry = try loadResource("registry")
        canonicalNames = Set(registry.languages)
        limit = max(1, maximumCachedLanguages)
    }

    public var version: String { registry.version }
    public var languages: [String] { registry.languages }

    public func canonicalLanguage(_ name: String) -> String? {
        let id = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return canonicalNames.contains(id) ? id : registry.aliases[id]
    }

    /// Unknown and empty language names produce unstyled text. No source text is cached.
    public func tokens(for source: String, language: String, ignoreIllegals: Bool = true) throws -> [HighlightToken] {
        guard !source.isEmpty, let id = canonicalLanguage(language) else { return [] }
        lock.lock()
        defer { lock.unlock() }
        do {
            return try ScannerSession(self, grammar: grammar(id), source: source, depth: 0, strict: !ignoreIllegals).run().tokens
        } catch ScanError.illegal {
            return []
        }
    }

    func automaticTokens(for source: String) throws -> [HighlightToken] {
        guard !source.isEmpty else { return [] }
        lock.lock()
        defer { lock.unlock() }
        return try detect(source, candidates: [], depth: 0)?.1.tokens ?? []
    }

    public func clearCache() {
        lock.lock()
        defer { lock.unlock() }
        cache.removeAll()
    }

    func scanAppend(_ source: String, language: String, from start: Int,
                    strict: Bool) throws -> (checkpoint: Int, tokens: [HighlightToken]) {
        guard !source.isEmpty, let id = canonicalLanguage(language) else { return (0, []) }
        lock.lock()
        defer { lock.unlock() }
        let grammar = try grammar(id)
        let scanner = ScannerSession(self, grammar: grammar, source: source, depth: 0, strict: strict)
        let limit = grammar.barriers?.limit(in: scanner.units) ?? 0
        let result = try scanner.run(from: start, commitBefore: limit)
        return (scanner.checkpoint, result.tokens)
    }

    // Only called within the outer parse lock. Recursive languages share the same registry.
    func grammar(_ id: String) throws -> Grammar {
        clock &+= 1
        if let cached = cache[id] {
            cache[id]?.use = clock
            return cached.value
        }
        let loaded: Grammar = try loadResource(id)
        if cache.count >= limit, let oldest = cache.min(by: { $0.value.use < $1.value.use }) {
            cache.removeValue(forKey: oldest.key)
        }
        cache[id] = (loaded, clock)
        return loaded
    }

    func detect(_ source: String, candidates: [String], depth: Int) throws -> (String, ScanResult)? {
        var best: (String, ScanResult)?
        var bestGrammar: Grammar?
        for id in candidates.isEmpty ? registry.detectable : candidates {
            guard let name = canonicalLanguage(id) else { continue }
            let grammar = try grammar(name)
            do {
                let scan = ScannerSession(self, grammar: grammar, source: source, depth: depth, strict: true, scoring: true)
                let result = try scan.run()
                if result.score > (best?.1.score ?? 0) ||
                    (result.score == best?.1.score && bestGrammar?.superset == name) {
                    best = (name, result)
                    bestGrammar = grammar
                }
            } catch ScanError.illegal {
                continue
            }
        }
        return best
    }
}
