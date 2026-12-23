#if canImport(UIKit)
    import UIKit

    /// Mutable UIKit configuration for callers migrating from HighlighterSwift.
    /// Access an instance from one serial context.
    public final class Highlighter {
        private let engine: NativeHighlighter?
        public var ignoreIllegals = false
        public var themeChanged: ((Theme) -> Void)?
        public private(set) var theme: Theme {
            didSet { themeChanged?(theme) }
        }

        /// Theme selection and plain text rendering work even without a grammar registry.
        public init() {
            engine = try? NativeHighlighter()
            theme = Theme(.defaultLight, font: nil)
        }

        /// Reuse a shared NativeHighlighter to avoid duplicating compiled grammar caches.
        public init(engine: NativeHighlighter?) {
            self.engine = engine
            theme = Theme(.defaultLight, font: nil)
        }

        public func clearCache() {
            engine?.clearCache()
        }

        public func availableThemes() -> [String] { HighlightPalette.allCases.map(\.rawValue) }
        public func supportedLanguages() -> [String] { engine?.languages ?? [] }

        public func setTheme(_ palette: HighlightPalette, withFont: String? = nil, ofSize: CGFloat? = nil) {
            let font = withFont.flatMap { UIFont(name: $0, size: ofSize ?? 14) }
            theme = Theme(palette, font: font)
        }

        /// An unknown name leaves the current theme unchanged.
        @discardableResult
        public func setTheme(_ name: String, withFont: String? = nil, ofSize: CGFloat? = nil) -> Bool {
            guard let palette = HighlightPalette(rawValue: name) else { return false }
            setTheme(palette, withFont: withFont, ofSize: ofSize)
            return true
        }

        public func highlight(_ code: String, as languageName: String? = nil,
                              doFastRender: Bool = true) -> NSAttributedString? {
            highlight(code, as: languageName, doFastRender: doFastRender, lineNumbering: nil)
        }

        /// Both rendering options use native attributes. No HTML is generated.
        public func highlight(_ code: String, as languageName: String? = nil, doFastRender: Bool = true,
                              lineNumbering: LineNumberData? = nil) -> NSAttributedString? {
            autoreleasepool {
                let tokens: [HighlightToken]
                if let engine, let languageName {
                    // Keep the legacy unknown-language result distinct from a failed load.
                    guard let id = engine.canonicalLanguage(languageName) else { return nil }
                    tokens = (try? engine.tokens(for: code, language: id, ignoreIllegals: ignoreIllegals)) ?? []
                } else {
                    tokens = (try? engine?.automaticTokens(for: code)) ?? []
                }
                let paragraph = NSMutableParagraphStyle()
                paragraph.lineSpacing = max(0, theme.lineSpacing)
                paragraph.paragraphSpacing = max(0, theme.paraSpacing)
                let text = NativeHighlighter.render(code, tokens: tokens, palette: theme.palette,
                                                    font: theme.codeFont, paragraph: paragraph)
                return lineNumbering?.apply(to: text) ?? text
            }
        }
    }

    public final class Theme {
        fileprivate let palette: HighlightPalette
        public var name: String { palette.rawValue }
        public var themeBackgroundColour: UIColor { palette.backgroundColor }
        public var codeFont: UIFont
        public var fontSize: CGFloat { codeFont.pointSize }
        public var lineSpacing: CGFloat = 0
        public var paraSpacing: CGFloat = 0

        fileprivate init(_ palette: HighlightPalette, font: UIFont?) {
            self.palette = palette
            codeFont = font ?? UIFont(name: "Courier", size: 14) ?? .monospacedSystemFont(ofSize: 14, weight: .regular)
        }

        public func setCodeFont(_ font: UIFont) { codeFont = font }
    }

    public struct LineNumberData {
        public var numberStart = 1 {
            didSet { numberStart = max(1, numberStart) }
        }
        public var minWidth = 1 {
            didSet { minWidth = max(2, minWidth) }
        }
        public var separator = "  " {
            didSet { if separator.isEmpty { separator = "  " } }
        }
        public var usingDarkTheme: Bool
        public var lineBreak: String
        public var fontSize: CGFloat

        public init() {
            usingDarkTheme = false
            lineBreak = "\n"
            fontSize = 16
        }

        public init(usingDarkTheme: Bool = false, lineBreak: String = "\n", fontSize: CGFloat = 16) {
            minWidth = 2
            self.usingDarkTheme = usingDarkTheme
            self.lineBreak = lineBreak
            self.fontSize = fontSize
        }

        fileprivate func apply(to text: NSAttributedString) -> NSAttributedString {
            guard !lineBreak.isEmpty else { return text }
            let lines = text.string.components(separatedBy: lineBreak)
            let start = UInt(numberStart)
            var maximum = start + UInt(lines.count - 1)
            var width = minWidth
            while maximum > 99 {
                maximum /= 100
                width += 1
            }
            let color: UIColor = usingDarkTheme ? .white : .black
            let attributes: [NSAttributedString.Key: Any] = [
                .foregroundColor: color.withAlphaComponent(0.2),
                .font: UIFont.monospacedSystemFont(ofSize: fontSize, weight: .ultraLight)
            ]
            let result = NSMutableAttributedString(string: "")
            var offset = 0
            for (index, line) in lines.enumerated() {
                let digits = String(start + UInt(index))
                let prefix = String(repeating: "0", count: max(0, width - digits.count)) + digits + separator
                result.append(NSAttributedString(string: prefix, attributes: attributes))
                let count = line.utf16.count
                result.append(text.attributedSubstring(from: NSRange(location: offset, length: count)))
                result.append(NSAttributedString(string: lineBreak, attributes: attributes))
                offset += count + lineBreak.utf16.count
            }
            return NSAttributedString(attributedString: result)
        }
    }
#endif
