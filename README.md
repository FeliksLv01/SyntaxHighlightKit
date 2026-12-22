# NativeHighlight

独立的 Swift Package，面向 iOS 15+ 和 macOS 12+。SwiftPM 5.9 及以上可直接使用随包提供的规则。运行时依赖 Foundation，iOS 渲染使用 UIKit。无需 JavaScriptCore、Node、WebView 或网络。

## 快速开始

在 Xcode 中将此目录添加为本地 Swift Package，选择 NativeHighlight 产品。一次创建实例，多次调用。

```swift
import NativeHighlight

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
- iOS 提供 highlight.js Base16 Default Light 和 Default Dark 的主作用域颜色。背景色由调用方通过 `HighlightPalette.backgroundColor` 读取。复杂 CSS 选择器、段落样式和其他主题未实现。
- 单实例串行扫描，按需编译正则，默认缓存 12 种语法。用 `maximumCachedLanguages` 调整上限，或调用 `clearCache()` 释放缓存。不会缓存代码正文或渲染结果。

## 范围与限制

语法来自 [highlight.js 11.13.0](https://github.com/highlightjs/highlight.js/releases/tag/11.13.0)。离线导出编译后的模式图、关键词、捕获组及回调类型。Swift 执行状态栈和条件回调。加载语法时，共享扫描器识别无需捕获组的标识符、固定符号、空白和转义等规则，直接按 UTF-16 查找。其余规则仍交由 Foundation 的 ICU 正则处理。每个表达式复用尚未消费的匹配位置。

调用方需指定代码语言。部分内嵌语法会按上游规则自动选择子语言。每次调用重新处理完整字符串。长文本建议放在后台队列，外层应限制单次输入大小。包含嵌套和停滞保护，单次正则搜索没有硬超时。ECMAScript 和 ICU 语义有差异，当前测试通过不能保证任意输入等价。

## 验证

```sh
swift test -c release
Tools/check.sh
```

第一条只需 Swift，未指定语料路径时会跳过上游语料测试。第二条需要 macOS、Node 20+、npm、curl 和网络，安装锁定的开发依赖，校验上游源码归档的 SHA-256，重新生成规则及测试数据，执行完整 Release 测试。也可通过 `HLJS_ARCHIVE` 指向已下载的 11.13.0 源码归档绝对路径。已生成的语料可用 `NATIVE_FIXTURES="$PWD/Tools/fixtures.json" swift test -c release` 复测。

## 升级 highlight.js

导出器按正则结构识别可优化的规则。新增关键字通常只影响生成的数据。函数名和参数名规则改变后，如果无法确认分隔符和标识符的关系，就跳过该项优化，交给通用正则路径处理。上游内部编译结构、新回调或 ECMAScript 与 ICU 的语义差异仍可能需要改代码。未知回调会中止导出。

1. 核对新版本源码归档的 SHA-256，在 `Tests/NativeHighlightTests/Baselines.json` 添加版本记录。用该版 JS 的实际输出确认用例数、非法输入数、标记数量和 Swift 调用标记等预期。另行核对规则总数和扫描器覆盖率。
2. 运行 `Tools/check.sh <版本号>` 在临时目录验证已登记的版本。例如 `Tools/check.sh 11.12.0` 不会改写当前语法和依赖锁文件。检查失败时先与同版本 JS 对照，确认差异来自上游还是移植。
3. 正式升级时更新 `Tools/package.json` 中的 highlight.js 和 @highlightjs/cdn-assets 精确版本，更新 npm 锁文件。执行 `Tools/check.sh` 重新生成随包语法，检查差异、更新第三方说明并复测性能与颜色。

[两个版本的测试记录](Benchmarks/Results/versions.txt)

[真机性能和兼容性报告](Benchmarks/Results/index.html) · [复测说明](Benchmarks/README.md) · [第三方说明](THIRD_PARTY.md)
