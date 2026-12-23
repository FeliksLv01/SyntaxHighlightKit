import Foundation
#if canImport(UIKit)
    import UIKit
#endif

/// One nonempty UTF-16 range in the input. Outer scopes precede their children.
public struct HighlightToken: Equatable, Sendable {
    public let scope: String
    public let range: NSRange
}

/// Reuse one instance to share compiled grammar tables. Calls on one instance are serialized.
public final class SyntaxHighlighter: @unchecked Sendable {
    private let registry: Registry
    private let canonicalNames: Set<String>
    private let limit: Int
    private let lock = NSLock()
    private var cache: [String: (value: Grammar, use: UInt64)] = [:]
    private var clock: UInt64 = 0
    #if canImport(UIKit)
        private var memoryWarningObserver: NSObjectProtocol?
    #endif

    public init(maximumCachedLanguages: Int = 12) throws {
        registry = try loadResource("registry")
        canonicalNames = Set(registry.languages)
        limit = max(1, maximumCachedLanguages)
        #if canImport(UIKit)
            memoryWarningObserver = NotificationCenter.default.addObserver(
                forName: UIApplication.didReceiveMemoryWarningNotification,
                object: nil,
                queue: nil
            ) { [weak self] _ in
                self?.clearCache()
            }
        #endif
    }

    deinit {
        #if canImport(UIKit)
            if let memoryWarningObserver {
                NotificationCenter.default.removeObserver(memoryWarningObserver)
            }
        #endif
    }

    public var version: String { registry.version }
    public var languages: [String] { registry.languages }

    public func canonicalLanguage(_ name: String) -> String? {
        let id = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return canonicalNames.contains(id) ? id : registry.aliases[id]
    }

    /// Unknown and empty language names produce unstyled text. Passing `nil` scores eligible languages.
    /// No source text is cached.
    public func tokens(for source: String, language: String? = nil, ignoreIllegals: Bool = true) throws -> [HighlightToken] {
        guard !source.isEmpty else { return [] }
        guard let language else {
            return try automaticTokens(for: source)
        }
        guard let id = canonicalLanguage(language) else { return [] }
        lock.lock()
        defer { lock.unlock() }
        return try autoreleasepool {
            do {
                return try ScannerSession(self, grammar: grammar(id), source: source, depth: 0, strict: !ignoreIllegals).run().tokens
            } catch ScanError.illegal {
                return []
            }
        }
    }

    public func makeStream(language: String, ignoreIllegals: Bool = true) -> HighlightStream {
        HighlightStream(highlighter: self, language: language, ignoreIllegals: ignoreIllegals)
    }

    func automaticTokens(for source: String) throws -> [HighlightToken] {
        guard !source.isEmpty else { return [] }
        lock.lock()
        defer { lock.unlock() }
        return try autoreleasepool {
            try detect(source, candidates: [], depth: 0)?.1.tokens ?? []
        }
    }

    public func clearCache() {
        lock.lock()
        defer { lock.unlock() }
        cache.removeAll()
    }

    func scanAppend(_ source: String, units: [UInt16]? = nil, language: String, from start: Int,
                    strict: Bool) throws -> (checkpoint: Int, tokens: [HighlightToken]) {
        guard !source.isEmpty, let id = canonicalLanguage(language) else { return (0, []) }
        lock.lock()
        defer { lock.unlock() }
        return try autoreleasepool {
            let grammar = try grammar(id)
            let scanner = ScannerSession(self, grammar: grammar, source: source, units: units, depth: 0, strict: strict)
            let limit = grammar.barriers?.limit(in: scanner.units) ?? 0
            let result = try scanner.run(from: start, commitBefore: limit)
            return (scanner.checkpoint, result.tokens)
        }
    }

    // Only called within the outer parse lock. Recursive languages share the same registry.
    func grammar(_ id: String) throws -> Grammar {
        clock &+= 1
        if let cached = cache[id] {
            cache[id]?.use = clock
            return cached.value
        }
        let loaded: Grammar = try loadResource(id)
        storeGrammar(id, loaded)
        return loaded
    }

    private func cachedGrammar(_ id: String) -> Grammar? {
        guard let cached = cache[id] else { return nil }
        clock &+= 1
        cache[id]?.use = clock
        return cached.value
    }

    private func storeGrammar(_ id: String, _ loaded: Grammar) {
        if cache[id] != nil {
            clock &+= 1
            cache[id] = (loaded, clock)
            return
        }
        if cache.count >= limit, let oldest = cache.min(by: { $0.value.use < $1.value.use }) {
            cache.removeValue(forKey: oldest.key)
        }
        clock &+= 1
        cache[id] = (loaded, clock)
    }

    func detect(_ source: String, candidates: [String], depth: Int) throws -> (String, ScanResult)? {
        let text = source as NSString
        let units = Array(source.utf16)
        var best: (String, ScanResult)?
        var bestGrammar: Grammar?
        var bestWasCached = false
        for id in candidates.isEmpty ? registry.detectable : candidates {
            guard let name = canonicalLanguage(id) else { continue }
            try autoreleasepool {
                let fromCache = cachedGrammar(name)
                let grammar: Grammar
                if let fromCache {
                    grammar = fromCache
                } else {
                    grammar = try loadResource(name)
                }
                do {
                    let scan = ScannerSession(self, grammar: grammar, source: source, text: text, units: units,
                                              depth: depth, strict: true, scoring: true)
                    let result = try scan.run()
                    if result.score > (best?.1.score ?? 0) ||
                        (result.score == best?.1.score && bestGrammar?.superset == name) {
                        best = (name, result)
                        bestGrammar = grammar
                        bestWasCached = fromCache != nil
                    }
                } catch ScanError.illegal {
                    return
                }
            }
        }
        if let best, let bestGrammar, !bestWasCached {
            storeGrammar(best.0, bestGrammar)
        }
        return best
    }
}
