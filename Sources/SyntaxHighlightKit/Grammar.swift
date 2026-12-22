import Foundation

struct Registry: Decodable {
    let version: String
    let languages: [String]
    let aliases: [String: String]
    let detectable: [String]
}

struct KeywordSet: Decodable {
    let pattern: Int
    let words: [String: String]
    let scores: [String: Double]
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

final class Mode: Decodable {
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
    let patterns: [String]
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
    private lazy var compiled = [NSRegularExpression?](repeating: nil, count: patterns.count)

    func regex(_ index: Int) throws -> NSRegularExpression {
        if let cached = compiled[index] { return cached }
        var options: NSRegularExpression.Options = [.anchorsMatchLines]
        if insensitive { options.insert(.caseInsensitive) }
        let regex = try NSRegularExpression(pattern: patterns[index], options: options)
        compiled[index] = regex
        return regex
    }
}

func loadResource<T: Decodable>(_ name: String) throws -> T {
    guard let url = Bundle.module.url(forResource: name, withExtension: "nh", subdirectory: "Grammars") else {
        throw CocoaError(.fileNoSuchFile)
    }
    let compressed = try NSData(contentsOf: url, options: .mappedIfSafe)
    return try JSONDecoder().decode(T.self, from: compressed.decompressed(using: .zlib) as Data)
}
