# 基准测试与复测

本目录保留实验源码、测量数据和本地 HTML 报告。克隆后可在浏览器打开各组的 `Results/index.html`。[工具说明](../Tools/README.md)列出重建命令。下列真机性能和体积报告来自双主题构建，当前 249 主题版的对照仅用于验证样式。

| 实验 | 方法与数据 |
| --- | --- |
| 全量高亮、正则和内存 | [真机报告](Results/index.html) · [原始数据](Results/) |
| 全量与流式追加、JS 与 Tree-sitter、应用体积 | [实验方法](Streaming/README.md) · [报告](Streaming/Results/index.html) · [原始数据](Streaming/Results/) |
| 语法存储和 Swift 代码生成 | [实验方法](Codegen/README.md) · [报告](Codegen/Results/index.html) · [原始数据](Codegen/Results/) |
| 249 款主题兼容性 | [比较方法和已知差异](Themes/README.md) |

## 真机复测

[打开 2026-12-22 的报告](Results/index.html)。下列工程仅供测试，不在 SwiftPM 产品依赖中。需要 macOS、Xcode、XcodeGen、Python 3、iPhone 和签名团队。先在包根目录运行 `Tools/check.sh`，再进入本目录。设置 `DEV` 为目标设备标识、`TEAM` 为签名团队、`BID` 为可用的测试应用标识。两款测试应用共用该标识，安装下一款时会覆盖前一款。

```sh
cd Benchmarks
export DEV TEAM BID
build_benchmark() {
    xcodegen generate --spec "$1.yml" &&
    xcodebuild build -project "$2.xcodeproj" -scheme "$2" \
      -configuration Release -destination 'generic/platform=iOS' \
      -derivedDataPath "$3" DEVELOPMENT_TEAM="$TEAM" CODE_SIGN_STYLE=Automatic \
      PRODUCT_BUNDLE_IDENTIFIER="$BID" &&
    xcrun devicectl device install app --device "$DEV" "$3/Build/Products/Release-iphoneos/$2.app"
}
check_colors() {
    DEVICECTL_CHILD_BENCH_MODE=compat DEVICECTL_CHILD_IGNORE_ILLEGAL="$1" \
      xcrun devicectl device process launch --device "$DEV" --terminate-existing --console "$BID"
}
work=$(mktemp -d)
build_benchmark project HighlightBenchmark "$work/legacy"
check_colors 0
python3 run.py
```

`run.py` 以新进程交替跑现用版和原生版。计时数据写入 `records/`，已有轮次会跳过，重新开始前请将旧目录移走。比较时让设备保持解锁并检查所有进程的热状态和错误数。为排除 JS 版本差异，在单独的副本中使用同版本 JS。

```sh
node ../Tools/control.cjs "$work/legacy/SourcePackages/checkouts/HighlighterSwift"
build_benchmark control HighlightBenchmark "$work/control"
check_colors 0
check_colors 1
python3 run.py --control
```

控制组脚本从空的 `Benchmarks/HighlighterSwift` 路径开始，仅读取 SwiftPM 检出目录。它将 11.13.0 的 CDN 资源补齐到 194 种语言，复用包装库和主题。严格模式和宽松模式分别在独立进程中执行。

```sh
python3 Regex/prepare.py
build_benchmark regex RegexBenchmark "$work/regex"
xcrun devicectl device process launch --device "$DEV" --terminate-existing --console "$BID"
(cd Size && python3 measure.py)
```

`Regex/prepare.py` 在临时目录给扫描器添加记录代码，收集 10 种语言在 20 行、200 行时的下一匹配查找。真机程序先验证首个范围，将编译失败和结果不同的调用排除在计时之外。REGEX 行依次给出语言、行数、轮次、参与计时的查找数、无法编译的查找数、范围不同的查找数、Foundation 毫秒、Swift Regex 毫秒以及各自命中次数。仅验证首个匹配范围，未验证每个捕获组。

`Results/` 保留原始计时和筛选后的兼容性日志。COMPAT 行给出样例数和失败数。CORPUS 行给出主题、可比较数、无结果数、原文改变数、颜色不同的样例数、可比较 UTF-16 单元数、不同颜色单元数。其后的 COLOR 行为另测的十种短样例。运行 `python3 report.py` 从保留数据重建本次报告。报告中的设备、语料和颜色结论对应本次实测，脚本不会读取新产生的 records 目录。

## 原生引擎优化复测

从包根目录运行 `python3 Benchmarks/check_prefixes.py <旧版源码目录>`，将先前版本与当前扫描器在同一批输入上的范围、顺序及作用域逐一比较。需先执行 `Tools/check.sh`。对比脚本会编译指定目录内的 Swift 文件，请使用自己信任的本地源码。

要复测分阶段耗时，在安装原生基准应用后，运行以下命令。每种语言分别预热，随后对同一份代码执行纯扫描和完整渲染。两者均包含扫描器，计时结果不能相加。

```sh
DEVICECTL_CHILD_BENCH_ENGINE=native DEVICECTL_CHILD_BENCH_MODE=scan \
  xcrun devicectl device process launch --device "$DEV" --terminate-existing --console "$BID"
python3 run.py --native
```

本次优化后重跑了原生、颜色、语法、正则回放和包体测试。报告的现用版和同版本 JS 耗时沿用同日真机基线。原生引擎仍使用完整输入，不缓存之前的输出。

## 复杂正则优化

本次对比使用共享扫描器版和复杂正则优化版。两个测试应用使用相同的签名与标识。设置 `PREVIOUS_APP` 和 `CURRENT_APP` 为各自的 Release 真机 .app 绝对路径，移走已有 records 目录后在 Benchmarks 下运行 `python3 run.py --compare`。程序交替安装和启动前后两版，分别测量三轮。安装时间不计入测试。

在包根目录执行 `python3 Benchmarks/check_prefixes.py <旧版源码目录> --corpus`，完成前缀对比后在 Mac 交替执行两版扫描器。每个样例先预热一次，再测一次，两次均核对输出。每轮输出依次包含版本、轮次、输入数量、非空标记总数和总耗时（毫秒）。上游语料测试独立于 iOS 的完整富文本路径。

共享规则与 ICU 的专项对照由 `CharacterRuleTests` 执行。正则回放会把共享扫描器接管的规则也记录在内，专门比较两套正则引擎。本轮在同一台 iPhone 上重新采集回放数据，每轮包含 10,662 次匹配。
