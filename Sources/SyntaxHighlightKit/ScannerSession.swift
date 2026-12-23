import Foundation

enum ScanError: Error {
    case illegal, stalled, nestingLimit
}

struct ScanResult {
    var tokens: [HighlightToken] = []
    var score = 0.0
}

struct SearchHit {
    let range: NSRange
    let groups: NSTextCheckingResult?
}

struct Match {
    let result: SearchHit
    let rule: Rule
    var range: NSRange { result.range }
    var start: Int { range.location }
    var end: Int { NSMaxRange(range) }

    func group(_ offset: Int) -> NSRange? {
        if offset == 0 { return range }
        guard let groups = result.groups, offset < groups.numberOfRanges else { return nil }
        let r = groups.range(at: offset)
        return r.location == NSNotFound ? nil : r
    }
}

struct Frame {
    let index: Int
    let delimiter: String?
    var token: Int?
}

final class ScannerSession {
    let engine: NativeHighlighter
    let grammar: Grammar
    let source: String
    let text: NSString
    let units: [UInt16]
    let characterRules: [CharacterRule?]
    let depth: Int
    let strict: Bool
    // Detection can start at any nesting depth. Explicit scans only need tokens.
    private let scoring: Bool
    var links: LinkPositions?
    private var result = ScanResult()
    private var frames: [Frame] = []
    private var continuations: [String: [Frame]] = [:]
    private var hits: [String: Int] = [:]
    private var pending = 0
    private var length: Int { units.count }
    private var top: Mode { grammar.modes[frames[frames.count - 1].index] }

    init(_ engine: NativeHighlighter, grammar: Grammar, source: String,
         text: NSString? = nil, units: [UInt16]? = nil,
         depth: Int, strict: Bool, scoring: Bool = false) {
        self.engine = engine
        self.grammar = grammar
        self.source = source
        self.text = text ?? (source as NSString)
        self.units = units ?? Array(source.utf16)
        characterRules = grammar.characterRules
        self.depth = depth
        self.strict = strict
        self.scoring = scoring
        lookahead = Array(repeating: nil, count: grammar.patternCount)
        exhausted = Array(repeating: false, count: grammar.patternCount)
    }

    private func emit(_ scope: String, _ range: NSRange) {
        if range.length > 0 { result.tokens.append(HighlightToken(scope: scope, range: range)) }
    }

    private func open(_ index: Int, at start: Int, delimiter: String? = nil) throws {
        guard frames.count < 512 else { throw ScanError.nestingLimit }
        var frame = Frame(index: index, delimiter: delimiter)
        if let scope = grammar.modes[index].scope {
            frame.token = result.tokens.count
            result.tokens.append(HighlightToken(scope: scope, range: NSRange(location: start, length: 0)))
        }
        frames.append(frame)
    }

    private func close(_ frame: Frame, at end: Int) {
        guard let index = frame.token else { return }
        let token = result.tokens[index]
        result.tokens[index] = HighlightToken(scope: token.scope,
                                              range: NSRange(location: token.range.location, length: end - token.range.location))
    }

    private func keywords(_ mode: Mode, _ range: NSRange) throws {
        guard let key = mode.keywords, range.length > 0 else { return }
        let set = grammar.keywordSets[key]
        func visit(_ r: NSRange) {
            let raw = text.substring(with: r)
            let word = grammar.insensitive ? raw.lowercased() : raw
            guard let entry = set.entries[word] else { return }
            if scoring && hits[word, default: 0] < 7 {
                hits[word, default: 0] += 1
                result.score += entry.score
            }
            if !entry.scope.hasPrefix("_") { emit(entry.scope, r) }
        }
        if let scanner = characterRules[set.pattern] {
            var offset = range.location
            while let word = scanner.find(in: units, from: offset, to: NSMaxRange(range)), word.length > 0 {
                visit(word)
                offset = NSMaxRange(word)
            }
        } else {
            let regex = try grammar.regex(set.pattern)
            regex.enumerateMatches(in: source, range: range) { match, _, _ in
                if let r = match?.range, r.length > 0 { visit(r) }
            }
        }
    }

    private func flush(to end: Int) throws {
        guard end > pending else { return }
        let range = NSRange(location: pending, length: end - pending)
        defer { pending = end }
        let mode = top
        if mode.sub == nil && mode.auto == nil {
            try keywords(mode, range)
            return
        }
        guard depth < 8 else { return }
        let part = text.substring(with: range)
        let name: String
        let child: ScanResult
        let scoreChild = scoring && mode.relevance > 0
        if let sub = mode.sub, let id = engine.canonicalLanguage(sub) {
            let session = ScannerSession(engine, grammar: try engine.grammar(id), source: part,
                                         depth: depth + 1, strict: false, scoring: scoreChild)
            name = sub
            child = try session.run(continuing: continuations[sub])
            continuations[sub] = session.frames
        } else if let ids = mode.auto, let best = try engine.detect(part, candidates: ids, depth: depth + 1) {
            (name, child) = best
        } else {
            return
        }
        if scoreChild { result.score += child.score }
        emit("language:" + name, range)
        for token in child.tokens {
            emit(token.scope, NSRange(location: pending + token.range.location, length: token.range.length))
        }
    }

    private func emitGroups(_ scopes: [Scope], _ match: Match, keywordsFrom mode: Mode) throws {
        for spec in scopes {
            guard let r = match.group(spec.group) else { continue }
            if let scope = spec.scope { emit(scope, r) } else { try keywords(mode, r) }
        }
        pending = match.end
    }

    // For each expression only its earliest unconsumed match matters. A miss
    // remains a miss for the rest of this input. Transparent bounds keep anchors
    // and lookarounds independent of the advancing search range.
    private var lookahead: [SearchHit?]
    private var exhausted: [Bool]

    // For a call or a Swift parameter, the exported pattern requires a
    // delimiter after one or two names. Search back from that delimiter for
    // a conservative lower bound. ICU verifies the exact match and captures.
    private func possibleName(from index: Int, parameter: Bool) -> Int? {
        let delimiter: UInt16 = parameter ? 58 : 40
        var start = index + 1
        while start < length && units[start] != delimiter { start += 1 }
        guard start < length else { return nil }
        var names = parameter ? 2 : 1
        var hasNameCharacter = false
        while start > index {
            switch units[start - 1] {
            case 40, 41, 44, 58, 59, 91, 93, 123, 125:
                return start
            case 9 ... 13, 32:
                if hasNameCharacter {
                    names -= 1
                    if names == 0 { return start }
                    hasNameCharacter = false
                }
            case 33 ... 126:
                hasNameCharacter = true
            default:
                break
            }
            start -= 1
        }
        return index
    }

    private func next(from index: Int, skipping: Int = 0) throws -> Match? {
        var closest: Match?
        for rule in top.rules.dropFirst(skipping) {
            let key = rule.pattern
            if exhausted[key] || (!scoring && rule.relevanceOnly == true) { continue }
            let hit: SearchHit
            if let previous = lookahead[key], previous.range.location >= index {
                hit = previous
            } else {
                if lookahead[key] == nil, let required = grammar.requirements[key],
                   !required.contains(where: { text.range(of: $0, options: .literal).location != NSNotFound }) {
                    exhausted[key] = true
                    continue
                }
                var start = index
                if key == grammar.call || key == grammar.parameter {
                    guard let possible = possibleName(from: index, parameter: key == grammar.parameter) else {
                        exhausted[key] = true
                        continue
                    }
                    start = possible
                }
                if let scanner = characterRules[key] {
                    guard let range = scanner.find(in: units, from: start, to: length) else {
                        exhausted[key] = true
                        continue
                    }
                    hit = SearchHit(range: range, groups: nil)
                } else {
                    let regex = try grammar.regex(key)
                    let range = NSRange(location: start, length: length - start)
                    guard let match = regex.firstMatch(in: source, options: [.withTransparentBounds, .withoutAnchoringBounds],
                                                       range: range) else {
                        exhausted[key] = true
                        continue
                    }
                    hit = SearchHit(range: match.range, groups: match)
                }
                lookahead[key] = hit
            }
            if hit.range.location == index { return Match(result: hit, rule: rule) }
            if hit.range.location < (closest?.start ?? Int.max) { closest = Match(result: hit, rule: rule) }
        }
        if skipping > 0 && index < length { return try next(from: index + 1) }
        return closest
    }

    private func endFrame(_ match: Match) throws -> Int? {
        var i = frames.count - 1
        while i > 0 {
            let frame = frames[i]
            let mode = grammar.modes[frame.index]
            if let end = mode.end {
                let rest = NSRange(location: match.start, length: length - match.start)
                // A parent's terminator may have triggered this rule instead of our own.
                let matched = try (end == match.rule.pattern && match.result.groups == nil) ||
                    grammar.regex(end).firstMatch(in: source, options: .anchored, range: rest) != nil
                if matched && acceptsEnd(mode, frame, match) {
                    while i > 1 && grammar.modes[frames[i].index].endsParent == true { i -= 1 }
                    return i
                }
            }
            if mode.endsWithParent != true { break }
            i -= 1
        }
        return nil
    }

    private func finish(_ match: Match, through index: Int) throws -> Int {
        let origin = top
        let endMode = grammar.modes[frames[index].index]
        if let scopes = origin.endScopes {
            try flush(to: match.start)
            try emitGroups(scopes, match, keywordsFrom: origin)
        } else if origin.skip != true {
            try flush(to: origin.returnEnd == true || origin.excludeEnd == true ? match.start : match.end)
        }
        while frames.count > index {
            let mode = top
            if scoring && mode.skip != true && mode.sub == nil && mode.auto == nil { result.score += mode.relevance }
            close(frames.removeLast(), at: pending)
        }
        if let starts = endMode.starts { try open(starts, at: pending) }
        return origin.returnEnd == true ? match.start : match.end
    }

    private(set) var checkpoint = 0

    func run(continuing previous: [Frame]? = nil, from start: Int = 0, commitBefore limit: Int = 0) throws -> ScanResult {
        pending = start
        checkpoint = start
        if let previous {
            for frame in previous { try open(frame.index, at: 0, delimiter: frame.delimiter) }
        } else {
            try open(0, at: 0)
        }
        var index = start
        var retry: Int?
        var lastBegin = -1
        var stagnant = 0
        var lastIndex = -1
        while index <= length {
            if lastIndex == index {
                stagnant += 1
                guard stagnant < 1024 else { throw ScanError.stalled }
            } else {
                stagnant = 0
                lastIndex = index
            }
            // A closed root frame has no delimiter, nested scope, pending
            // keyword or continuation to restore. Keep the whole input for
            // transparent lookbehind and absolute UTF-16 offsets.
            if index > checkpoint, index <= limit, frames.count == 1, pending == index,
               retry == nil, lastBegin < 0, continuations.isEmpty {
                checkpoint = index
            }
            guard let match = try next(from: index, skipping: retry ?? 0) else { break }
            retry = nil
            if lastBegin == match.start && match.rule.kind == .end && match.range.length == 0 {
                index = match.start + 1
                continue
            }
            lastBegin = -1
            switch match.rule.kind {
            case .begin:
                guard let child = match.rule.mode else { throw ScanError.stalled }
                let mode = grammar.modes[child]
                lastBegin = match.start
                guard accepts(mode.before, match), accepts(mode.beginAction, match) else {
                    retry = match.rule.retry
                    index = match.start + (retry == nil ? 1 : 0)
                    continue
                }
                if mode.skip != true {
                    try flush(to: mode.excludeBegin == true ? match.end : match.start)
                }
                let parent = top
                try open(child, at: pending, delimiter: delimiter(mode, match))
                if let scopes = mode.beginScopes { try emitGroups(scopes, match, keywordsFrom: parent) }
                index = mode.returnBegin == true ? match.start : match.end
            case .end:
                if let frame = try endFrame(match) {
                    index = try finish(match, through: frame)
                } else {
                    index = match.start + max(1, match.range.length)
                }
            case .illegal:
                if strict { throw ScanError.illegal }
                index = match.start + max(1, match.range.length)
            }
        }
        try flush(to: length)
        for frame in frames { close(frame, at: length) }
        result.tokens.removeAll { $0.range.length == 0 }
        return result
    }
}
