#if canImport(UIKit)
    import UIKit

    /// Primary-scope colors from the bundled highlight.js Base16 Default themes.
    public enum HighlightPalette: Sendable {
        case defaultLight, defaultDark

        public var backgroundColor: UIColor {
            self == .defaultLight ? Colors.lightBackground : Colors.darkBackground
        }

        private enum Colors {
            static let lightBackground = rgb(0xf8f8f8)
            static let darkBackground = rgb(0x181818)
            static let light = makePalette(dark: false)
            static let dark = makePalette(dark: true)

            static func rgb(_ value: Int) -> UIColor {
                UIColor(red: CGFloat(value >> 16) / 255, green: CGFloat((value >> 8) & 255) / 255,
                        blue: CGFloat(value & 255) / 255, alpha: 1)
            }

            static func makePalette(dark: Bool) -> [String: UIColor] {
                let base = rgb(dark ? 0xd8d8d8 : 0x383838)
                var colors = ["": base, "comment": rgb(dark ? 0x585858 : 0xb8b8b8),
                              "tag": rgb(dark ? 0xb8b8b8 : 0x585858),
                              "subst": base, "punctuation": base, "operator": base.withAlphaComponent(0.7)]
                for (hex, scopes) in [
                    (0xab4642, "bullet variable template-variable selector-tag name deletion"),
                    (0xdc9656, "symbol number link attr literal"),
                    (0xf7ca88, "title strong"),
                    (0xa1b56c, "code addition string"),
                    (0x86c1b9, "built_in doctag quote regexp"),
                    (0x7cafc2, "attribute section"),
                    (0xba8baf, "type template-tag keyword emphasis"),
                    (0xa16946, "meta")
                ] {
                    let color = rgb(hex)
                    for key in scopes.split(separator: " ") { colors[String(key)] = color }
                }
                return colors
            }
        }

        fileprivate var colors: [String: UIColor] {
            self == .defaultLight ? Colors.light : Colors.dark
        }
    }

    extension NativeHighlighter {
        /// Applies outer styles first, then nested overrides. No HTML round trip.
        public func attributedString(for source: String, language: String, ignoreIllegals: Bool = true,
                                     palette: HighlightPalette = .defaultLight,
                                     font: UIFont = .monospacedSystemFont(ofSize: 15, weight: .regular)) throws -> NSAttributedString {
            let tokens = try tokens(for: source, language: language, ignoreIllegals: ignoreIllegals)
            let colors = palette.colors
            let value = NSMutableAttributedString(string: source, attributes: [.font: font, .foregroundColor: colors[""]!])
            value.beginEditing()
            for token in tokens {
                let key = token.scope.firstIndex(of: ".").map { String(token.scope[..<$0]) } ?? token.scope
                if let color = colors[key] { value.addAttribute(.foregroundColor, value: color, range: token.range) }
                if key == "strong" || key == "emphasis" {
                    let trait: UIFontDescriptor.SymbolicTraits = key == "strong" ? .traitBold : .traitItalic
                    if let descriptor = font.fontDescriptor.withSymbolicTraits(trait) {
                        value.addAttribute(.font, value: UIFont(descriptor: descriptor, size: font.pointSize), range: token.range)
                    }
                }
            }
            value.endEditing()
            return NSAttributedString(attributedString: value)
        }
    }
#endif
