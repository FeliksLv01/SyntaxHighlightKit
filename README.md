# SyntaxHighlightKit

Native Swift syntax highlighting for **194 languages**, with 249 built-in themes and append-only streaming for Markdown code blocks. Use UIKit attributed strings on iOS or UTF-16 token ranges on iOS and macOS.

[简体中文](README.zh-CN.md) · [Grammar and theme tools](Tools/README.md) · [Benchmarks](#benchmarks)

The Swift package includes grammar tables derived from [highlight.js 11.13.0](https://github.com/highlightjs/highlight.js/tree/11.13.0). It runs offline using Foundation and UIKit. There are no external package dependencies, JavaScriptCore calls, or build plugins.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="Documentation/Images/themes-dark.png">
  <source media="(prefers-color-scheme: light)" srcset="Documentation/Images/themes-light.png">
  <img width="100%" alt="UIKit rendering of Swift, Python, TypeScript and SQL with four built-in palettes" src="Documentation/Images/themes-light.png">
</picture>

[Light preview](Documentation/Images/themes-light.png) · [Dark preview](Documentation/Images/themes-dark.png)

## Installation

Requires Swift 5.9 or later and iOS 15+ or macOS 12+. In Xcode, add `https://github.com/FeliksLv01/SyntaxHighlightKit.git` and select the **SyntaxHighlightKit** product. Choose version 0.2.1 up to the next minor version. For a Swift package, add this entry under `dependencies` in `Package.swift`.

```swift
.package(url: "https://github.com/FeliksLv01/SyntaxHighlightKit.git", .upToNextMinor(from: "0.2.1"))
```

Add the product to your target's dependencies.

```swift
.product(name: "SyntaxHighlightKit", package: "SyntaxHighlightKit")
```

## Render a code block on iOS

Pass the language string from your Markdown parser directly. Reuse one `SyntaxHighlighter` instance to share compiled grammar caches, and apply the resulting text to your view on the main thread.

```swift
import SyntaxHighlightKit

let highlighter = try SyntaxHighlighter()
let code = "const price = 42"
let text = try highlighter.attributedString(for: code, language: "js", palette: .github)
let background = HighlightPalette.github.backgroundColor
```

- Pass a typed `HighlightPalette` case (such as `.githubDark`) or resolve a string name via `HighlightPalette(rawValue: "github-dark")`. Enumerate all 249 built-in themes with `HighlightPalette.allCases`.
- Unknown or empty language names preserve the original text with the base style. Omitting `language` (passing `nil`) scores eligible languages, which can be expensive. Specifying a language skips top-level scoring; embedded content can still trigger its own detection.
- `ignoreIllegals` defaults to `true` for unfinished code. Pass `false` for strict mode, where illegal syntax falls back to unstyled text.

### Follow the iOS appearance

Your view chooses the palette. Call this helper when the label first appears and whenever its interface style changes.

```swift
import UIKit
import SyntaxHighlightKit

@MainActor
func render(_ code: String, language: String, in label: UILabel, using highlighter: SyntaxHighlighter) throws {
    let palette: HighlightPalette = label.traitCollection.userInterfaceStyle == .dark ? .githubDark : .github
    label.backgroundColor = palette.backgroundColor
    label.attributedText = try highlighter.attributedString(for: code, language: language, palette: palette)
}
```

For an active stream, refresh the existing text with `try block.appendAttributedString("", palette: palette)` and update the view's background with `palette.backgroundColor`.

## Read tokens on iOS and macOS

```swift
import Foundation
import SyntaxHighlightKit

let highlighter = try SyntaxHighlighter()
let code = "print('你好 👋')"
let tokens = try highlighter.tokens(for: code, language: "py")
for token in tokens {
    print(token.scope, (code as NSString).substring(with: token.range))
}
```

Ranges are UTF-16 offsets into the original string. Outer scopes precede nested ones. `highlighter.languages` lists canonical names and `highlighter.canonicalLanguage(_:)` resolves aliases. Unknown languages produce an empty token list. `SyntaxHighlighter` defaults to permissive parsing and serializes scans per instance. It caches up to 12 grammars by default. Use `maximumCachedLanguages` to tune that limit or `clearCache()` to release cached grammars (iOS also clears the cache automatically on memory warnings).

## Stream a Markdown fence

Create one stream per code block. Pass only the newly arrived text to each call. Each result represents the entire block so far.

```swift
import SyntaxHighlightKit

let highlighter = try SyntaxHighlighter()
let block = highlighter.makeStream(language: "python")
let first = try block.append("def price")
let second = try block.append("(n):\n    return n * 2")
let finalTokens = try block.finish()
```

On iOS call `appendAttributedString(_:palette:font:)` in place of `append(_:)` to receive a complete attributed string. To change the theme, pass an empty chunk with the new palette. Use the stream on one serial queue. A successful `finish()` rescans the full input, returns final tokens and resets the stream. Start a new stream for edits or a language change.

Swift, Python, JavaScript, TypeScript, JSON, Java, Kotlin, Go, SQL and Bash can reuse a parsed prefix. Other languages rescan the entire block. Long lines and incomplete constructs can still require extensive rescanning. Run large inputs off the main thread. ICU and ECMAScript regular expressions differ, so matching the test corpus cannot guarantee identical results for every input.

## Benchmarks

iPhone 12 · iOS 27.2 · Release · 200 lines of Swift. The streaming run appended three characters at a time and returned the full attributed string on each of 1,143 updates.

| Measurement | SyntaxHighlightKit | Tree-sitter | HighlighterSwift |
| --- | ---: | ---: | ---: |
| Highlight once, median | 3.571 ms | 3.131 ms | 29.113 ms |
| Streaming update, median | 0.317 ms | 1.315 ms | 14.872 ms |
| Total streaming time | 367 ms | 1,507 ms | 17,631 ms |
| Peak memory increase across 14 streaming workloads | 3.11 MiB | 16.64 MiB | 13.02 MiB |

These historical results used the **two-theme, grouped Swift build**. The current 249-theme package has not been timed. SyntaxHighlightKit and TreeSitterHighlighting 0.1.1 reused incremental state. HighlighterSwift 3.1.0 used its bundled highlight.js 11.11.1 and highlighted each prefix in full. Timings exclude view layout and the final `finish()` call. Totals and peak memory increases are medians of three runs.

[Method and inputs](Benchmarks/Streaming/README.md) · [Raw measurements](Benchmarks/Streaming/Results/) · [Full HTML report](Benchmarks/Streaming/Results/index.html) (open locally)

## Development and results

Run `swift test -c release` on macOS. The two corpus tests require fixtures. [Tools/README.md](Tools/README.md) covers full verification, regeneration and upgrades. Node.js is used only by development tools.

| Check | What it compares |
| --- | --- |
| [Grammar fixtures](Tests/SyntaxHighlightKitTests/CompatibilityTests.swift) | 912 upstream samples across 194 languages, including strict parsing |
| [Automatic detection](Tests/SyntaxHighlightKitTests/AutomaticDetectionTests.swift) | Language, relevance score and token ranges against highlight.js on 199 of those samples |
| [Streaming tests](Tests/SyntaxHighlightKitTests/StreamingTests.swift) | 18,075 prefixes against full rescans across the ten incremental languages |
| [Theme checks](Benchmarks/Themes/README.md) | 249 palettes across seven code samples, with known color and weight differences |

The default SwiftPM product ships compressed grammar resources. [Generated Swift variants](Benchmarks/Codegen/README.md) are separate experiments.

## License

SyntaxHighlightKit’s original code is available under the [MIT License](LICENSE). The bundled highlight.js grammars retain the [BSD 3-Clause license](ThirdPartyLicenses/highlight.js.txt) and [copyright notice](NOTICE.txt). See [theme licenses](THEME_NOTICES.md) and [third-party materials](THIRD_PARTY.md) for other terms.
