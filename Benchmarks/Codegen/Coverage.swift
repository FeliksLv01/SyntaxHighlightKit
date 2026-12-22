import Foundation

// Measure coverage separately from the candidate package and its token output.
@main
struct Coverage {
    struct Input: Decodable {
        let insensitive: Bool
        let patterns: [String]
    }

    static func main() throws {
        let data = FileHandle.standardInput.readDataToEndOfFile()
        let languages = try JSONDecoder().decode([Input].self, from: data)
        var fastPatterns = 0
        var fastLanguages = 0
        for language in languages {
            let count = language.patterns.filter {
                CharacterRule($0, insensitive: language.insensitive) != nil
            }.count
            fastPatterns += count
            if count > 0 { fastLanguages += 1 }
        }
        print(fastPatterns, fastLanguages)
    }
}
