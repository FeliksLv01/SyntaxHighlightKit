#if canImport(UIKit)
    import UIKit

    extension HighlightPalette {
        public var backgroundColor: UIColor { styles.background }
    }

    struct PaletteStyles {
        enum Face { case regular, bold, italic }

        struct Rule {
            let scopes: String
            let foreground: UIColor?
            let background: UIColor?
            let font: Face?

            init(_ scopes: String, foreground: UInt32? = nil, background: UInt32? = nil,
                 opacity: CGFloat? = nil, font: Face? = nil) {
                self.scopes = scopes
                self.foreground = foreground.map { value in
                    let color = PaletteStyles.color(value)
                    return opacity.map { color.withAlphaComponent($0) } ?? color
                }
                self.background = background.map(PaletteStyles.color)
                self.font = font
            }
        }

        private static func color(_ rgba: UInt32) -> UIColor {
            UIColor(red: CGFloat(rgba >> 24) / 255, green: CGFloat((rgba >> 16) & 255) / 255,
                    blue: CGFloat((rgba >> 8) & 255) / 255, alpha: CGFloat(rgba & 255) / 255)
        }

        let background: UIColor
        let rules: [String: Rule]

        init(_ background: UInt32, _ groups: [Rule]) {
            self.background = Self.color(background)
            var rules = [String: Rule]()
            for group in groups {
                for key in group.scopes.split(separator: " ") { rules[String(key)] = group }
            }
            self.rules = rules
        }
    }

    extension SyntaxHighlighter {
        /// Applies outer styles first, then nested overrides. No HTML round trip.
        /// Passing `nil` for `language` scores eligible languages.
        public func attributedString(for source: String, language: String? = nil, ignoreIllegals: Bool = true,
                                     palette: HighlightPalette = .defaultLight,
                                     font: UIFont = .monospacedSystemFont(ofSize: 15, weight: .regular),
                                     paragraph: NSParagraphStyle? = nil) throws -> NSAttributedString {
            try autoreleasepool {
                let tokens = try tokens(for: source, language: language, ignoreIllegals: ignoreIllegals)
                return Self.render(source, tokens: tokens, palette: palette, font: font, paragraph: paragraph)
            }
        }

        static func render(_ source: String, tokens: [HighlightToken],
                                       palette: HighlightPalette, font: UIFont, reusing value: NSMutableAttributedString? = nil,
                                       from start: Int = 0, paragraph: NSParagraphStyle? = nil) -> NSAttributedString {
            let rules = palette.styles.rules
            var attributes: [NSAttributedString.Key: Any] = [.font: font]
            attributes[.paragraphStyle] = paragraph
            attributes[.foregroundColor] = rules["root"]?.foreground
            attributes[.backgroundColor] = rules["root"]?.background
            var variants = [PaletteStyles.Face: UIFont]()
            let buffer = value ?? NSMutableAttributedString(string: source, attributes: attributes)
            buffer.beginEditing()
            if let value {
                let range = NSRange(location: start, length: value.length - start)
                let suffix = start == 0 ? source : (source as NSString).substring(from: start)
                value.replaceCharacters(in: range, with: NSAttributedString(string: suffix, attributes: attributes))
            }
            for token in tokens where token.range.location >= start {
                let key = token.scope.firstIndex(of: ".").map { String(token.scope[..<$0]) } ?? token.scope
                guard let rule = rules[key] else { continue }
                if let color = rule.foreground { buffer.addAttribute(.foregroundColor, value: color, range: token.range) }
                if let color = rule.background { buffer.addAttribute(.backgroundColor, value: color, range: token.range) }
                if let face = rule.font {
                    if variants[face] == nil {
                        let trait: UIFontDescriptor.SymbolicTraits = face == .bold ? .traitBold : .traitItalic
                        let descriptor = face == .regular ? nil : font.fontDescriptor.withSymbolicTraits(trait)
                        variants[face] = descriptor.map { UIFont(descriptor: $0, size: font.pointSize) } ?? font
                    }
                    buffer.addAttribute(.font, value: variants[face]!, range: token.range)
                }
            }
            buffer.endEditing()
            return NSAttributedString(attributedString: buffer)
        }
    }

    struct StreamRendering {
        let palette: HighlightPalette
        let font: UIFont
        let value = NSMutableAttributedString(string: "")
    }

    extension HighlightStream {
        public func appendAttributedString(_ chunk: String, palette: HighlightPalette = .defaultLight,
                                           font: UIFont = .monospacedSystemFont(ofSize: 15, weight: .regular)) throws -> NSAttributedString {
            try autoreleasepool {
                let start = checkpoint
                let old = rendering
                let tokens = try append(chunk)
                // Only reuse attributes before a committed root boundary. Strict
                // rejection resets the checkpoint and clears all prior colors.
                let reuse = old?.palette == palette && old?.font == font && checkpoint >= start
                let buffer = (reuse ? old : nil) ?? StreamRendering(palette: palette, font: font)
                rendering = buffer
                return SyntaxHighlighter.render(source, tokens: tokens, palette: palette, font: font,
                                                reusing: buffer.value, from: reuse ? start : 0)
            }
        }
    }
#endif
