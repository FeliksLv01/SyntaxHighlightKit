# SyntaxHighlightKit

用 Swift 实现的语法高亮库，支持 **194 种语言、187 个别名和 249 款主题**。iOS 可直接生成富文本，iOS 和 macOS 均可获取 UTF-16 标记范围。支持 Markdown 代码块的流式追加。运行时无需 JavaScriptCore、Node.js、WebView 或网络。

[English](README.md) · [脚本使用](Tools/README.md) · [基准测试](#基准测试)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="Documentation/Images/themes-dark.png">
  <source media="(prefers-color-scheme: light)" srcset="Documentation/Images/themes-light.png">
  <img width="100%" alt="使用四款内置主题在 UIKit 中渲染 Swift、Python、TypeScript 和 SQL" src="Documentation/Images/themes-light.png">
</picture>

[浅色预览](Documentation/Images/themes-light.png) · [深色预览](Documentation/Images/themes-dark.png)

## 快速开始

支持 Swift 5.9 及以上版本、iOS 15+ 和 macOS 12+。用 Xcode 添加 `https://github.com/FeliksLv01/SyntaxHighlightKit.git`，选择从 `0.1.3` 起的下一个次要版本范围，并链接 `SyntaxHighlightKit` 产品。也可在 `Package.swift` 的依赖列表中添加以下声明。

```swift
.package(url: "https://github.com/FeliksLv01/SyntaxHighlightKit.git", .upToNextMinor(from: "0.1.3"))
```

在使用它的 target 依赖列表中添加产品。

```swift
.product(name: "SyntaxHighlightKit", package: "SyntaxHighlightKit")
```

### iOS 高亮

`Highlighter()` 直接返回实例。迁移 HighlighterSwift 时，替换依赖和导入语句，去掉初始化处的 `if let`、`?` 或 `!`。

```swift
import SyntaxHighlightKit

let highlighter = Highlighter()
highlighter.setTheme(.github)
let text = highlighter.highlight("let price = 42", as: "swift")
let background = highlighter.theme.themeBackgroundColour
```

内置主题可以直接用枚举。动态配置可沿用字符串，例如 `highlighter.setTheme("github", withFont: "Courier", ofSize: 15)`。字符串无效时返回 `false`，当前主题不变。

语法索引或规则加载失败时，保留原文并应用主题基础样式。索引不可用时 `supportedLanguages()` 返回空数组。索引可用但传入未知语言时，`highlight` 沿用旧库约定返回 `nil`。

`Highlighter` 保留了主题和语言列表、主题切换回调、字体、行间距和行号等常用接口。默认主题为 `default-light`，`ignoreIllegals` 默认为 `false`。省略语言时会对候选语言评分，耗时较高。指定语言后跳过顶层评分，内嵌代码仍可按语法规则单独识别。请在同一串行队列使用实例。

兼容范围限于 UIKit。两个 `doFastRender` 取值都走原生富文本渲染。旧库的 HTML 渲染路径、任意 CSS、开放继承以及部分可写主题属性未覆盖。主题使用主要作用域，忽略复合选择器和网页布局。遇到重复声明按样式表顺序取最后一个值，`1c-light` 的四位色值按 RGBA 解析。少量颜色和字重可能与旧库不同。自动识别结果也可能随语法版本变化。

### 跟随 iOS 深浅色模式

由视图根据当前外观选择主题。首次显示和界面外观变化时都调用下面的方法，更新文字和背景。切换主题不会改写先前返回的富文本。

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

流式高亮期间，可以用 `try block.appendAttributedString("", palette: palette)` 重绘已有内容，同时把视图背景设为 `palette.backgroundColor`。

### 底层语法引擎（iOS 和 macOS）

```swift
import SyntaxHighlightKit

let highlighter = try NativeHighlighter()
let code = "let price = 42"
let tokens = try highlighter.tokens(for: code, language: "swift")

#if canImport(UIKit)
let styled = try highlighter.attributedString(
    for: code,
    language: "swift",
    ignoreIllegals: false,
    palette: .defaultDark
)
#endif
```

- `version`、`languages`、`canonicalLanguage(_:)` 提供语法版本、194 种语言和 187 个别名的查询。未知或空语言返回空标记，UIKit 仍保留原文。
- `HighlightToken.range` 使用原文 UTF-16 偏移，嵌套范围按外层到内层输出。macOS 可直接消费这些标记。
- `ignoreIllegals` 默认开启，适合未写完的片段。传入 `false` 可匹配 HighlighterSwift 3.1.0 的默认行为，遇到语法标记为非法的内容会让整段退回纯文本。
- iOS 提供 HighlighterSwift 3.1.0 内置的 249 款主题。通过 `HighlightPalette.allCases` 枚举，或用 `HighlightPalette(rawValue: "github-dark")` 按原名查找。用 `palette.backgroundColor` 获取代码块背景色。
- 单实例串行扫描，按需编译正则，默认缓存 12 种语法。用 `maximumCachedLanguages` 调整上限，或调用 `clearCache()` 释放缓存。引擎本身不缓存代码正文或渲染结果，追加会话会保留正在处理的代码块。

## 流式追加

```swift
import SyntaxHighlightKit

let engine = try NativeHighlighter()
let block = HighlightStream(engine: engine, language: "python")
let first = try block.append("def price")
let second = try block.append("(n):\n    return n * 2")
let finalTokens = try block.finish()
```

每个代码块使用一个 `HighlightStream(engine:language:)`。每次只传新文本，调用 `append(_:)` 获取当前完整标记，或在 iOS 调用 `appendAttributedString(_:)` 获取当前完整富文本。结束时 `finish()` 全量计算最终标记并重置。会话在单一串行上下文使用，支持 10 种语言增量恢复，其余使用全量回退。

## 基准测试

iPhone 12 · iOS 27.2 · Release。输入为 200 行 Swift 代码，流式测试每次追加 3 个字符，共更新 1,143 次，每次返回完整富文本。

| 测量项 | SyntaxHighlightKit | Tree-sitter | HighlighterSwift |
| --- | ---: | ---: | ---: |
| 整段高亮一次，中位数 | 3.571 ms | 3.131 ms | 29.113 ms |
| 流式单次更新，中位数 | 0.317 ms | 1.315 ms | 14.872 ms |
| 流式累计耗时 | 367 ms | 1,507 ms | 17,631 ms |
| 14 组流式输入的进程内存峰值增量 | 3.11 MiB | 16.64 MiB | 13.02 MiB |

这组历史数据来自**双主题、分组编译的 Swift 构建**，当前 249 主题版尚未重测。SyntaxHighlightKit 和 TreeSitterHighlighting 0.1.1 均使用增量模式。HighlighterSwift 3.1.0 使用自带的 highlight.js 11.11.1，每次全量渲染。计时不含界面排版和最后的 `finish()`，累计耗时和内存增量取三轮中位数。

[测量方法与输入](Benchmarks/Streaming/README.md) · [原始数据](Benchmarks/Streaming/Results/) · [完整 HTML 报告](Benchmarks/Streaming/Results/index.html)（克隆后在本地打开）

默认 SwiftPM 产品使用压缩语法资源，[Swift 代码生成实验](Benchmarks/Codegen/README.md)可独立生成其他版本。

## 范围与限制

语法来自 [highlight.js 11.13.0](https://github.com/highlightjs/highlight.js/releases/tag/11.13.0)。离线导出编译后的模式图、关键词、捕获组及回调类型。Swift 执行状态栈和条件回调。加载语法时，共享扫描器识别无需捕获组的标识符、固定符号、空白和转义等规则，直接按 UTF-16 查找。其余规则仍交由 Foundation 的 ICU 正则处理。每个表达式复用尚未消费的匹配位置。

`NativeHighlighter` 和 `HighlightStream` 需要指定语言。部分内嵌语法会按上游规则自动选择子语言。单次高亮接口每次调用重新处理完整字符串。长文本建议放在后台队列，外层应限制单次输入大小。包含嵌套和停滞保护，单次正则搜索没有硬超时。ECMAScript 和 ICU 语义有差异，当前测试通过不能保证任意输入等价。

## 验证和许可

在 macOS 上运行 `swift test -c release`。未指定语料路径时会跳过两个语料测试。[脚本说明](Tools/README.md)介绍如何生成语料并执行完整测试。已对照 highlight.js 11.13.0 的 912 份上游语料，其中 199 份还比对了自动识别的语言、相关性分数和着色范围。另用 18,075 个追加前缀对比增量和全量结果。[主题测试](Benchmarks/Themes/README.md)记录了与 HighlighterSwift 的差异。

SyntaxHighlightKit 的原创代码采用 [MIT 许可](LICENSE)。随包分发的 highlight.js 语法表保留 [BSD 3-Clause 许可](ThirdPartyLicenses/highlight.js.txt)和[版权声明](NOTICE.txt)。其他资源的条款见[主题许可](THEME_NOTICES.md)和[第三方说明](THIRD_PARTY.md)。
