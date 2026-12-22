# Swift 代码生成实验

[打开四版 Release 对比](Results/index.html)。实验只在单独目录创建 Swift Package，默认产品继续使用按语言压缩的 JSON。四种格式都支持相同的 SyntaxHighlightKit API、语言别名、回调和缓存策略。

## 一次生成并验证

在 SyntaxHighlightKit 仓库根目录运行。需要 macOS、Swift、Python 3.10+、Node 20+、npm 和 curl。输出路径必须尚不存在。

```sh
Tools/check.sh 11.13.0 grouped .build/examples/grouped
Tools/check.sh 11.13.0 packed .build/examples/packed
Tools/check.sh 11.13.0 table .build/examples/table
Tools/check.sh 11.13.0 direct .build/examples/direct
```

选一种即可。新版本尚未登记时，把已核对的对应 GitHub tag 源码归档 SHA-256 作为第四个参数。可通过 `HLJS_ARCHIVE` 传入已下载的归档绝对路径。只使用可信上游发行版，离线生成过程会加载相应的 npm 包。

```sh
Tools/check.sh "$VERSION" packed ".build/examples/packed-$VERSION" "$SHA256"
```

脚本在临时目录固定 npm 版本，校验上游归档，生成语法图和 JS 标记预期，将图编译为指定格式，最后运行 Swift Release 测试。成功后才输出可直接作为本地依赖的包。切换版本不会修改仓库当前依赖或已审核的测试记录。新版本候选记录位于输出目录的 `Tests/SyntaxHighlightKitTests/Baselines.json`。标记来自 JS，覆盖率来自独立编译的 CharacterRule 探针。发布前审核差异。

### 生成内容

| 格式 | 保存方式 | 运行时加载 |
|---|---|---|
| direct | 每种语言一个 Swift 工厂，使用 Mode、Rule 和 KeywordSet 描述匹配顺序、跳转、作用域和词表 | 按需构造对象，无 JSON 和解压 |
| packed | 同一语法图按字段编码，用掩码表示可选字段，按语言压缩，Base64 内嵌于 Swift | 读取需要的字符串，解码、解压并执行生成的 Swift 读取方法 |
| grouped | 小语法共用最多 32 KiB 的未压缩块，较大的语言独占一块 | 解压目标块后仅构造当前语言的规则 |
| table | 与 packed 相同的压缩内容，整合为一个 Rules.nh，Swift 保存偏移与长度 | 首次访问资源，按语言取出并解压 |

例如 Swift 生成器会把模式展开成下面这样的构造语句。规则顺序决定同一位置优先选哪条，数字引用当前语言的表达式和子模式。

```swift
modes.append(Mode(scope: "string", rules: [.begin(6, 4), .end(5)], end: 5, relevance: 1))
```

分组版数据见[流式实验](../Streaming/Results/index.html)。四种格式均保留 CharacterRule 和 ICU 的正则匹配。大部分新增语法只需要重新生成。上游使用未知 JS 回调、改变内部编译结果或引入不兼容正则时，仍需人工适配。生成器也依赖当前 Swift 模型字段和入口文件结构，修改这些结构后需复验。引擎不在应用内运行 JS。

## 复测

- 在 `Benchmarks/Size` 里对每个包执行 `python3 measure.py --package "$PACKAGE"`，保存其最后一行 JSON。四个包使用相同的空应用作为参照。
- 按 [基准工程说明](../README.md) 构建四份同签名的 HighlightBenchmark.app，只改变工程配置中的 SyntaxHighlightKit 本地包路径，使用同一份 11.13.0 fixtures 和同一份 HighlighterSwift。准备专用测试机和应用标识，轮换安装会覆盖该标识下的测试应用。
- 在根目录设置 `DEV`、`BID`，使用新的结果目录运行下方命令。每版各四轮，每轮两个进程。中断后可继续尚未完成的轮次。复测结束后可卸载专用测试应用。
- `report.py` 无参数时从随附数据重建本轮报告。传入测试输出目录时替换计时数据，包体和版本记录分别保存在 `Results/sizes.json`、`Results/checks.txt`，需使用相同构建和版本。报告中的设备信息和结论对应本次实测。

```sh
python3 Benchmarks/Codegen/phone.py "$RUNS" --base "$BASE_APP" --direct "$DIRECT_APP" --packed "$PACKED_APP" --table "$TABLE_APP"
python3 Benchmarks/Codegen/report.py "$RUNS"
```
