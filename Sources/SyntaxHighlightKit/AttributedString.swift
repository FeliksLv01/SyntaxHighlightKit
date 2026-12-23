#if canImport(UIKit) || canImport(AppKit)
    #if canImport(UIKit)
        import UIKit
        public typealias HighlightColor = UIColor
        public typealias HighlightFont = UIFont
    #elseif canImport(AppKit)
        import AppKit
        public typealias HighlightColor = NSColor
        public typealias HighlightFont = NSFont
    #endif

    extension HighlightPalette {
        public var backgroundColor: HighlightColor { styles.background }
    }

    struct PaletteStyles {
        enum Face { case regular, bold, italic }

        struct Rule {
            let scopes: String
            let foreground: HighlightColor?
            let background: HighlightColor?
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

        private static func color(_ rgba: UInt32) -> HighlightColor {
            let r = CGFloat(rgba >> 24) / 255
            let g = CGFloat((rgba >> 16) & 255) / 255
            let b = CGFloat((rgba >> 8) & 255) / 255
            let a = CGFloat(rgba & 255) / 255
            #if canImport(UIKit)
                return UIColor(red: r, green: g, blue: b, alpha: a)
            #else
                return NSColor(srgbRed: r, green: g, blue: b, alpha: a)
            #endif
        }

        let background: HighlightColor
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
                                     font: HighlightFont = .monospacedSystemFont(ofSize: 15, weight: .regular),
                                     paragraph: NSParagraphStyle? = nil) throws -> NSAttributedString {
            try autoreleasepool {
                let tokens = try tokens(for: source, language: language, ignoreIllegals: ignoreIllegals)
                return Self.render(source, tokens: tokens, palette: palette, font: font, paragraph: paragraph)
            }
        }

        static func render(_ source: String, tokens: [HighlightToken],
                                       palette: HighlightPalette, font: HighlightFont, reusing value: NSMutableAttributedString? = nil,
                                       from start: Int = 0, paragraph: NSParagraphStyle? = nil) -> NSAttributedString {
            let rules = palette.styles.rules
            var attributes: [NSAttributedString.Key: Any] = [.font: font]
            attributes[.paragraphStyle] = paragraph
            attributes[.foregroundColor] = rules["root"]?.foreground
            attributes[.backgroundColor] = rules["root"]?.background
            var variants = [PaletteStyles.Face: HighlightFont]()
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
                        variants[face] = Self.fontVariant(face, from: font)
                    }
                    buffer.addAttribute(.font, value: variants[face]!, range: token.range)
                }
            }
            buffer.endEditing()
            return NSAttributedString(attributedString: buffer)
        }

        private static func fontVariant(_ face: PaletteStyles.Face, from font: HighlightFont) -> HighlightFont {
            guard face != .regular else { return font }
            #if canImport(UIKit)
                let trait: UIFontDescriptor.SymbolicTraits = face == .bold ? .traitBold : .traitItalic
                let descriptor = font.fontDescriptor.withSymbolicTraits(trait)
                return descriptor.map { UIFont(descriptor: $0, size: font.pointSize) } ?? font
            #else
                let trait: NSFontDescriptor.SymbolicTraits = face == .bold ? .bold : .italic
                let descriptor = font.fontDescriptor.withSymbolicTraits(trait)
                return NSFont(descriptor: descriptor, size: font.pointSize) ?? font
            #endif
        }
    }

    struct StreamRendering {
        let palette: HighlightPalette
        let font: HighlightFont
        let value = NSMutableAttributedString(string: "")
    }

    extension HighlightStream {
        public func appendAttributedString(_ chunk: String, palette: HighlightPalette = .defaultLight,
                                           font: HighlightFont = .monospacedSystemFont(ofSize: 15, weight: .regular)) throws -> NSAttributedString {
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
