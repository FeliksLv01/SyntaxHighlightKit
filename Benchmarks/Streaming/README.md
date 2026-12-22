# 完整代码与流式高亮

[查看真机结果](Results/index.html)。SyntaxHighlightKit 目前支持 194 种语言，增量恢复用于 Swift、Python、JavaScript、TypeScript、JSON、Java、Kotlin、Go、SQL 和 Bash。其余语言在同一个 API 下重新扫描全文。原有单次高亮入口继续接受完整字符串。

## 调用

```swift
import SyntaxHighlightKit

let engine = try NativeHighlighter()
let block = HighlightStream(engine: engine, language: "swift")
let first = try block.append("let x")
let second = try block.append(" = 42\n")
let finalTokens = try block.finish()
```

每个代码块单独建一个会话，在同一串行上下文调用。只传新追加的字符串。可在 UIKit 中用 `appendAttributedString(_:palette:font:)` 代替 `append(_:)`，返回截至当前的完整不可变富文本。不要把同一段文本分别传给两种追加方法。仅改变主题或字体时传空字符串即可。界面更新和异步任务的时序由调用方管理。

成功调用 `finish()` 会全量重新计算最终标记并释放会话中的代码、颜色缓存和恢复点。它只返回标记，不自动改写已交付的富文本。需要最终全量富文本时可在结束处用原始全文调用引擎的 `attributedString`。取消可直接释放会话。替换已有字符、切换语言或从新快照恢复时创建新会话。

## 工作原理和边界

- `Tools/resume.cjs` 在导出时分析正则，计算一个匹配连同前后断言最多可读取多少指定分隔符。Swift 扫描器据此估算追加时可能受影响的最早位置。括号列表、空白跨行和 JSON 键有独立规则。无法分析时不生成恢复方案。
- 只在回到根模式、无待处理文本、无重试和子语言延续时保存位置。下次从该处开始，保留完整原文供向后查看和绝对 UTF-16 索引使用。已提交的标记和样式可以复用，不保存旧字符串上的正则匹配结果。
- 未闭合结构、长单行或 JSX 等输入可能需要回扫很长的后缀。每次仍会创建完整 UTF-16 视图并返回完整快照，不能保证单次代价恒定。复杂正则或新语法也可能改变此前的匹配，最终以全量结果为准。
- 这次计时没有节流、合并请求或等待 Markdown 闭合。每个前缀同步生成一次富文本。适合用来评估高频调用，未包括 UI 布局和刷新。

## 实验设计

- 完整输入整段高亮一次。10 种语言各 40 行、Swift 200 行与少标点 Swift 40 行共 12 份，样本按轮换顺序执行，避免相邻输入相同。每轮先预热一遍，再测每个样本 30 次。三轮合计每份 90 个计时，十语言合计先对同一轮换周期内的十次调用求和。
- 流式逐次全量。每次把已经收到的完整代码交给 Native、无节点 ID 的 Tree-sitter 和两种 JS。输入按 Unicode 字素拆分。另测 Swift 40 行每次 1、7 字符，因此有 14 组计时。
- 流式增量。Native 仅接收新片段。Tree-sitter 接收完整前缀并复用节点 ID，缓存容量设为 1。HighlighterSwift 没有接入增量状态，表内 JS 均为全量。
- 时间包含语法处理和富文本生成，JS 包含通过 JavaScriptCore 调用 highlight.js 及 HTML 转换。计时使用 Courier 15、default-light 和宽松模式，Tree-sitter 使用自身的 highlightJS 主题。每次都在计时外核对原文。内存取每轮独立进程物理峰值减建引擎前占用，含预热与缓存。计时的热状态异常时丢弃该次进程结果，冷却后复跑。
- 兼容性另加 4 组边界输入。先在 Node 生成 highlight.js 11.13.0 的逐前缀标记。真机独立进程比较标记、各自的增量与全量富文本、Native 与两种 JS 的原文及逐 UTF-16 位置前景色。颜色比较忽略字体和段落属性。未要求 Tree-sitter 与 highlight.js 颜色一致。

## 复测

在实验仓库根目录运行。需要 macOS、Xcode、XcodeGen、Python 3.10+、Node 20+、npm、iOS 真机和签名。设置 `DEV`、`TEAM`、`BID`、`TREE`、`LEGACY`。后两项分别指向含四个 XCFramework 的 TreeSitterHighlighting 0.1.1 目录，以及原版 HighlighterSwift 3.1.0 检出目录，均为绝对路径。两个应用共用同一专用测试标识，安装时会覆盖该标识的已有应用。

```sh
work=$(mktemp -d)
(cd Tools && npm ci --ignore-scripts --include=dev)
export DEV TEAM BID TREE LEGACY
export PACKAGE="$work/grouped"
Tools/check.sh 11.13.0 grouped "$PACKAGE"
# 在空的 Benchmarks/HighlighterSwift 路径创建仅替换 JS 资源的副本
node Tools/control.cjs "$LEGACY"
JS_PACKAGE="$PWD/Benchmarks/HighlighterSwift" bash Benchmarks/Streaming/build.sh "$work/matched"
python3 Benchmarks/Streaming/run.py "$work/results"
JS_PACKAGE="$LEGACY" bash Benchmarks/Streaming/build.sh "$work/legacy"
python3 Benchmarks/Streaming/run.py "$work/results" --legacy
xcrun devicectl device uninstall app --device "$DEV" "$BID"
```

每次完整实验都使用新的结果目录。两种构建使用不同的文件名，可以将原版和同版本 JS 的结果存入同一目录。脚本会跳过已保存的计时轮次，失败后可从对应构建续跑。每个 JS 进程先验证应用内的脚本版本。原版为 11.11.1，替换版为 11.13.0。

`Results/` 保存逐次计时（微秒）、结束操作耗时、进程物理占用（字节）、热状态和校验结果。运行 `python3 Benchmarks/Streaming/report.py` 从这里重建本次报告。脚本校验录制数据的轮数、样本、热状态与已知差异。

## 包体复测

沿用上面的变量和两份 HighlighterSwift 源码，在仓库根目录生成逐语言内嵌版后运行。每组都会构建独立的空应用作为基准。下列命令把结果放在临时工作目录。

```sh
Tools/check.sh 11.13.0 packed "$work/packed"
export WORK="$work" MATCHED="$PWD/Benchmarks/HighlighterSwift"
(
  cd Benchmarks/Size
  python3 -B - <<'PYTHON'
import json, os, tempfile
from pathlib import Path
from measure import sizes, two_theme_sizes

work = Path(os.environ["WORK"])
results = {}
with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    results["grouped"] = sizes(
        root / "grouped", Path(os.environ["PACKAGE"]), stream=True,
        tree=Path(os.environ["TREE"]), highlighter=Path(os.environ["LEGACY"]),
    )
    results["packed"] = sizes(
        root / "packed", work / "packed", stream=True,
        highlighter=Path(os.environ["MATCHED"]),
    )
    results["resources"] = sizes(root / "resources", Path("../.."), stream=True)
    for label, source in (("legacyTwo", "LEGACY"), ("matchedTwo", "MATCHED")):
        results[label] = two_theme_sizes(
            root / label, Path(os.environ["PACKAGE"]), Path(os.environ[source])
        )
(work / "sizes.json").write_text(json.dumps(results, indent=2) + "\n")
PYTHON
)
```

`grouped` 包含分组内嵌版、HighlighterSwift 原版与 TreeSitterHighlighting 0.1.1，`packed` 包含逐语言内嵌版和仅替换 JS 脚本的 HighlighterSwift，`resources` 为仓库默认规则包。`legacyTwo` 和 `matchedTwo` 分别使用上述两版 JS，仅保留 `default-light.css` 与 `default-dark.css`。脚本在临时副本内调整 SwiftPM 资源声明，编译后检查 ZIP 中只包含预期的两个 CSS 文件和一个 JS 脚本，逐字节对照源文件。两组均同时构建分组 DSL 版。裁剪只用于包体实验。

各组的 `Legacy` 均表示该组的 HighlighterSwift 目标。每组分别扣除本组 `Baseline`。每个目标的 `bytes` 是未签名 arm64 Release 应用全部文件的字节数，`executable` 是其中的主程序，`zip` 是按 Payload 目录结构以 DEFLATE 等级 6 压缩的大小。主程序去除调试和本地符号。链接映射用于核对 Tree-sitter 的语法入口。ZIP 数据仅用于对照。
