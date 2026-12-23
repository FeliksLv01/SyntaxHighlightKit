import Foundation

struct Registry: Decodable {
    let version: String
    let languages: [String]
    let aliases: [String: String]
    let detectable: [String]
}

struct KeywordSet: Decodable {
    struct Entry {
        let scope: String
        let score: Double
    }

    let pattern: Int
    let entries: [String: Entry]

    private enum CodingKeys: String, CodingKey {
        case pattern, words, scores
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        pattern = try container.decode(Int.self, forKey: .pattern)
        let words = try container.decode([String: String].self, forKey: .words)
        let scores = try container.decodeIfPresent([String: Double].self, forKey: .scores) ?? [:]
        var merged = [String: Entry]()
        merged.reserveCapacity(words.count)
        for (word, scope) in words {
            merged[word] = Entry(scope: scope, score: scores[word] ?? 1)
        }
        entries = merged
    }
}

struct Scope: Decodable {
    let group: Int
    let scope: String?
}

struct Rule: Decodable {
    enum Kind: String, Decodable { case begin, end, illegal }
    let kind: Kind
    let mode: Int?
    let pattern: Int
    let retry: Int?
    let relevanceOnly: Bool?
}

enum Action: String, Decodable {
    case notAfterDot, firstLine, shellComment, gcode, ini, symbol, yamlNode, yamlKey, jsx
    case reference, absolute, relative, any, delimiter, phpDelimiter, fence
}

struct Mode: Decodable {
    let scope: String?
    let keywords: Int?
    let rules: [Rule]
    let end: Int?
    let before: Action?
    let beginAction: Action?
    let endAction: Action?
    let beginScopes: [Scope]?
    let endScopes: [Scope]?
    let starts: Int?
    let relevance: Double
    let sub: String?
    let auto: [String]?
    let skip, excludeBegin, excludeEnd, returnBegin, returnEnd, endsParent, endsWithParent: Bool?
}

final class Grammar: Decodable {
    let insensitive: Bool
    private(set) var patterns: [String]
    let patternCount: Int
    let call: Int?
    let parameter: Int?
    let requirements: [Int: [String]]
    let keywordSets: [KeywordSet]
    let modes: [Mode]
    let symbols: Set<String>?
    let superset: String?
    let resume: [String]?
    private(set) lazy var barriers = resume.map(AppendBarriers.init)
    private(set) lazy var characterRules = patterns.map { CharacterRule($0, insensitive: insensitive) }
    private lazy var compiled = [NSRegularExpression?](repeating: nil, count: patternCount)

    private enum CodingKeys: String, CodingKey {
        case insensitive, patterns, call, parameter, requirements, keywordSets, modes, symbols, superset, resume
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        insensitive = try container.decode(Bool.self, forKey: .insensitive)
        let decodedPatterns = try container.decode([String].self, forKey: .patterns)
        patterns = decodedPatterns
        patternCount = decodedPatterns.count
        call = try container.decodeIfPresent(Int.self, forKey: .call)
        parameter = try container.decodeIfPresent(Int.self, forKey: .parameter)
        requirements = try container.decode([Int: [String]].self, forKey: .requirements)
        keywordSets = try container.decode([KeywordSet].self, forKey: .keywordSets)
        modes = try container.decode([Mode].self, forKey: .modes)
        symbols = try container.decodeIfPresent(Set<String>.self, forKey: .symbols)
        superset = try container.decodeIfPresent(String.self, forKey: .superset)
        resume = try container.decodeIfPresent([String].self, forKey: .resume)
    }

    func regex(_ index: Int) throws -> NSRegularExpression {
        if let cached = compiled[index] { return cached }
        var options: NSRegularExpression.Options = [.anchorsMatchLines]
        if insensitive { options.insert(.caseInsensitive) }
        let regex = try NSRegularExpression(pattern: patterns[index], options: options)
        compiled[index] = regex
        // Release the raw pattern string once compiled into ICU state.
        patterns[index] = ""
        return regex
    }
}

func loadResource<T: Decodable>(_ name: String) throws -> T {
    try autoreleasepool {
        guard let url = Bundle.module.url(forResource: name, withExtension: "nh", subdirectory: "Grammars") else {
            throw CocoaError(.fileNoSuchFile)
        }
        let compressed = try NSData(contentsOf: url, options: .mappedIfSafe)
        return try JSONDecoder().decode(T.self, from: compressed.decompressed(using: .zlib) as Data)
    }
}
