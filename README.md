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

Requires Swift 5.9 or later and iOS 15+ or macOS 12+. In Xcode, add `https://github.com/FeliksLv01/SyntaxHighlightKit.git` and select the **SyntaxHighlightKit** product. Choose version 0.1.3 up to the next minor version. For a Swift package, add this entry under `dependencies` in `Package.swift`.

```swift
.package(url: "https://github.com/FeliksLv01/SyntaxHighlightKit.git", .upToNextMinor(from: "0.1.3"))
```

Add the product to your target's dependencies.

```swift
.product(name: "SyntaxHighlightKit", package: "SyntaxHighlightKit")
```

## Render a code block on iOS

Pass the language string from your Markdown parser directly. Reuse the highlighter on one serial queue and apply the resulting text to the view on the main thread.

```swift
import SyntaxHighlightKit

let highlighter = Highlighter()
highlighter.setTheme(.github)
highlighter.ignoreIllegals = true

let code = "const price = 42"
let text = highlighter.highlight(code, as: "js")
let background = highlighter.theme.themeBackgroundColour
```

- `Highlighter()` always returns an instance. It starts with `.defaultLight`. Set `ignoreIllegals` to `true` for unfinished code.
- Use `setTheme(.githubDark)` for compile-time selection or `setTheme("github-dark", withFont: "Courier", ofSize: 15)` for preferences. An unknown name returns `false` and keeps the current theme. Enumerate choices with `HighlightPalette.allCases` or `availableThemes()`.
- An unrecognized language returns `nil` when the registry is available. A grammar loading failure preserves the original text with the base style. Omitting the language scores eligible languages, which can be expensive. Specifying a language skips top-level scoring. Embedded content can still trigger its own detection.

### Follow the iOS appearance

Your view chooses the theme. Call this helper when the label first appears and whenever its interface style changes. Changing the palette leaves previously returned attributed strings unchanged.

```swift
import UIKit
import SyntaxHighlightKit

@MainActor
func render(_ code: String, language: String, in label: UILabel, using highlighter: Highlighter) {
    let dark = label.traitCollection.userInterfaceStyle == .dark
    highlighter.setTheme(dark ? .githubDark : .github)
    label.backgroundColor = highlighter.theme.themeBackgroundColour
    label.attributedText = highlighter.highlight(code, as: language) ?? NSAttributedString(string: code)
}
```

For an active stream, refresh the existing text with `try block.appendAttributedString("", palette: palette)` and update the view's background with `palette.backgroundColor`.

### Migrating from HighlighterSwift

Change the dependency and import, then remove optional binding or force unwrapping from `Highlighter()`. The UIKit adapter accepts the 249 theme names bundled with HighlighterSwift 3.1.0. It supports line numbers, fonts, paragraph spacing and theme changes. Both values of `doFastRender` use the native renderer. HTML rendering, arbitrary CSS, and subclassing the original wrapper are outside its scope. [Theme comparison and known differences](Benchmarks/Themes/README.md).

## Read tokens on iOS and macOS

```swift
import Foundation
import SyntaxHighlightKit

let engine = try NativeHighlighter()
let code = "print('你好 👋')"
let tokens = try engine.tokens(for: code, language: "py")
for token in tokens {
    print(token.scope, (code as NSString).substring(with: token.range))
}
```

Ranges are UTF-16 offsets into the original string. Outer scopes precede nested ones. `engine.languages` lists canonical names and `engine.canonicalLanguage(_:)` resolves aliases. Unknown languages produce an empty token list. The engine defaults to permissive parsing and serializes scans per instance. It caches up to 12 grammars by default. Use `maximumCachedLanguages` to tune that limit or `clearCache()` to release the cached grammars.

## Stream a Markdown fence

Create one stream per code block. Pass only the newly arrived text to each call. Each result represents the entire block so far.

```swift
import SyntaxHighlightKit

let engine = try NativeHighlighter()
let block = HighlightStream(engine: engine, language: "python")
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
