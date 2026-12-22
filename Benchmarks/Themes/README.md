# UIKit 主题对照

以 [HighlighterSwift 3.1.0](https://github.com/smittytone/HighlighterSwift/tree/fe7aae9c9b31d3b296fd3d2dd575e1a207bb29e0) 为参照。语法来自 highlight.js 11.13.0，主题来自旧库随包 CSS，以保留既有的名称和配色。

## 2026-12-22 的 Release 结果

在 iOS 模拟器上，两个库均使用 Courier 15，开启 `ignoreIllegals`，使用默认渲染路径。每款主题分别高亮 Swift、JavaScript、Python、JSON、Diff、Markdown 和 XML 各一段。逐 UTF-16 位置检查前景、背景和字体样式标志。

| 检查项 | 结果 |
| --- | --- |
| 旧库支持的语言标识 | 全部包含 |
| 主题名称及代码块背景 | 249 / 249 一致 |
| 返回的原文 UTF-8 字节 | 1,743 / 1,743 一致 |
| 样例中逐字符颜色和字体标志 | 本轮 1,730 / 1,743 一致 |
| github、xcode、monokai、dracula、default-light、default-dark | 42 / 42 一致 |

本轮 13 个差异分别来自 `1c-light`（1）、`googlecode`（3）、`gradient-dark`（1）、`idea`（3）、`shades-of-purple`（1）、`tokyo-night-light`（4）。

- `1c-light` 的标签色为 `#444a`。旧库 Release 回退为灰色，SyntaxHighlightKit 使用 CSS 四位 RGBA。
- 另外五款有重复的颜色或字重声明。旧库通过字典遍历合并，重跑可能得到不同结果。SyntaxHighlightKit 按 CSS 顺序使用最后一个值。测试仅接受已核对的颜色变化或字重变化，其他差异会失败。
- 这组样例无法覆盖所有 token 组合、字体族、语言自动识别和 HTML 渲染。另行执行的 912 份上游语料检查的是与 highlight.js 11.13.0 的标记一致性。18,075 个追加前缀检查的是 SyntaxHighlightKit 增量和全量结果的一致性。

## 更名后的复核

以 SyntaxHighlightKit 模块名重跑同一组 1,743 个样例。主题名、背景色和原文仍全部一致。本轮 9 款主题的 27 个样例出现已知的颜色或字重差异，均符合对照测试中逐项列出的色值或字重条件。旧库合并重复声明时的顺序会改变，因此各轮差异数量可能不同。

## 复测

需要 Xcode、XcodeGen、iOS 模拟器。将 `LEGACY` 设为本地 HighlighterSwift 3.1.0 根目录的绝对路径，`SIM` 设为模拟器 UDID。在 SyntaxHighlightKit 根目录执行以下命令。

```sh
LEGACY="$LEGACY" SIM="$SIM" bash Benchmarks/Themes/check.sh
```

更新主题使用 `node Tools/themes.cjs "$LEGACY"`。检查 `Sources/SyntaxHighlightKit/Palettes.swift` 和 `THEME_NOTICES.md` 的差异，复跑对照测试。此步骤无需改动语法数据。
