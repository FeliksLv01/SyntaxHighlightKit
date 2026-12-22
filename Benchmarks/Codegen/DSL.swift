import Foundation

extension Rule {
    static func begin(_ pattern: Int, _ mode: Int, retry: Int? = nil, relevanceOnly: Bool? = nil) -> Rule {
        Rule(kind: .begin, mode: mode, pattern: pattern, retry: retry, relevanceOnly: relevanceOnly)
    }

    static func end(_ pattern: Int) -> Rule {
        Rule(kind: .end, mode: nil, pattern: pattern, retry: nil, relevanceOnly: nil)
    }

    static func illegal(_ pattern: Int) -> Rule {
        Rule(kind: .illegal, mode: nil, pattern: pattern, retry: nil, relevanceOnly: nil)
    }
}

extension KeywordSet {
    // Group keywords by scope and weight to avoid thousands of dictionary literals.
    init(_ pattern: Int, _ groups: [(String, Double, String)]) {
        var words = [String: String]()
        var scores = [String: Double]()
        for (scope, score, group) in groups {
            for part in group.utf8.split(separator: 0, omittingEmptySubsequences: false) {
                let word = String(decoding: part, as: UTF8.self)
                words[word] = scope
                if score != 1 { scores[word] = score }
            }
        }
        self.init(pattern: pattern, words: words, scores: scores)
    }
}
