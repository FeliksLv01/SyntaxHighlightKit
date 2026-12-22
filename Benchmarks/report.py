"""Rebuild the December 2026 report from its recorded samples, without a device."""

import json
import math
from pathlib import Path
from statistics import median

out = Path(__file__).resolve().parent / "Results"
samples = [json.loads(row) for row in (out / "samples.jsonl").read_text().splitlines()]
assert len(samples) == 252
assert not any(r["errors"] or r["thermalStart"] or r["thermal"] for r in samples)
engines = ["js", "js13", "native"]
columns = ["场景", "现用版", "同版本 JS", "原生 Swift", "现用版耗时 ÷ 原生"]
languages = list(dict.fromkeys(x["lang"] for x in samples if x["test"] == "unique200"))
assert len(languages) == 10


def p95(xs):
    return sorted(xs)[math.ceil(0.95 * len(xs)) - 1]


def group(engine, test, lang=None):
    return [
        x
        for x in samples
        if x["test"] == test
        and x["engine"] == engine
        and (not lang or x["lang"] == lang)
    ]


def stat(test, fn=median, lang=None):
    return [fn([v for x in group(e, test, lang) for v in x["ms"]]) for e in engines]


def batch(test):
    return [
        median(
            sum(sum(x["ms"]) for x in group(e, test) if x["round"] == n)
            for n in range(1, 4)
        )
        for e in engines
    ]


def end(key, mode=None):
    return [
        median(
            x[key] if key.endswith("MS") else (x[key] - x["base"]) / 2**20
            for x in group(e, "end")
            if not mode or x["mode"] == mode
        )
        for e in engines
    ]


def row(label, values):
    return [label, *[f"{x:.2f}" for x in values], f"{values[0] / values[2]:.2f}×"]


def table(labels, data):
    return (
        '<div class="wide"><table><thead><tr>'
        + "".join(f"<th>{x}</th>" for x in labels)
        + "</tr></thead><tbody>"
        + "".join(
            "<tr>" + "".join(f"<td>{x}</td>" for x in line) + "</tr>" for line in data
        )
        + "</tbody></table></div>"
    )


overall = [row("首次 Swift 20 行，含初始化", end("firstMS"))]
for n in (20, 200):
    key = f"unique{n}"
    overall += [
        row(f"{n} 行 · 单次 P50", stat(key)),
        row(f"{n} 行 · 单次 P95", stat(key, p95)),
        row(f"{n} 行 · 100 块总耗时", batch(key)),
    ]
overall += [
    row("Swift 200 行 · 重复 P50", stat("repeat200")),
    row("Swift 1,000 行 · P50", stat("unique1000")),
    row(
        "Swift 追加 40 次 · 总耗时",
        [median(sum(x["ms"]) for x in group(e, "append")) for e in engines],
    ),
]
by_lang = [row(name, stat("unique200", lang=name)) for name in languages]
memory = [
    [label, *[f"{x:.2f}" for x in end(k, mode)]]
    for label, k, mode in [
        ("首次渲染后", "cold", None),
        ("混合场景结束时", "current", "blocks"),
        ("混合场景峰值", "peak", "blocks"),
        ("追加场景峰值", "peak", "stream"),
    ]
]
rx = (out / "regex.txt").read_text().splitlines()
assert rx[0] == "COVER 5254 0 194 194"
rx = [r.split() for r in rx[1:]]
assert len(rx) == 60 and all(r[5:7] == ["0", "0"] and r[9] == r[10] for r in rx)


def regex_row(label, lines=None, name=None):
    rows = [
        r
        for r in rx
        if (not lines or r[2] == str(lines)) and (not name or r[1] == name)
    ]
    count = sum(int(r[4]) for r in rows if r[3] == "1")
    a, b = [
        median(sum(float(r[i]) for r in rows if r[3] == str(n)) for n in range(1, 4))
        for i in [7, 8]
    ]
    return [label, f"{count:,}", f"{a:.2f}", f"{b:.2f}", f"{b / a:.2f}×"]


regex_data = (
    [regex_row(f"全部 {n} 行", n) for n in [20, 200]]
    + [regex_row("两组总计")]
    + [regex_row(name + " · 200 行", 200, name) for name in languages]
)
sizes = json.loads((out / "sizes.json").read_text())
size_rows = [
    [
        label,
        *[
            f"{(sizes[e][key] - sizes['Baseline'][key]) / 1024:.1f}"
            for e in ["Legacy", "Native"]
        ],
    ]
    for label, key in [("应用文件字节总和", "bytes"), ("ZIP 压缩后", "zip")]
]
blocks = batch("unique200")
peak = end("peak", "blocks")
previous = [json.loads(r) for r in (out / "previous.jsonl").read_text().splitlines()]
scan = [json.loads(r) for r in (out / "scan.jsonl").read_text().splitlines()]
assert len(previous) == 84 and len(scan) == 43
assert not any(x["errors"] or x["thermal"] or x["thermalStart"] for x in previous)
corpus = [
    line.split()
    for line in (out / "corpus.txt").read_text().splitlines()
    if line.startswith("CORPUS ")
]
assert len(corpus) == 6 and all(line[3:5] == ["912", "39298"] for line in corpus)


def corpus_time(version):
    return median(float(r[5]) for r in corpus if r[1] == version)


assert not any(x["errors"] or x["thermal"] or x["thermalStart"] for x in scan)


def compare(label, old, current):
    return [label, f"{old:.2f}", f"{current:.2f}", f"{1 - current / old:.1%}"]


def old_stat(test, lang=None):
    return median(
        v
        for x in previous
        if x["test"] == test and (not lang or x["lang"] == lang)
        for v in x["ms"]
    )


def old_batch(test):
    return median(
        sum(sum(x["ms"]) for x in previous if x["test"] == test and x["round"] == n)
        for n in range(1, 4)
    )


improvements = [
    compare(
        "首次高亮 · ms",
        median(x["firstMS"] for x in previous if x["test"] == "end"),
        end("firstMS")[2],
    ),
    compare(
        "Swift 200 行 · ms",
        old_stat("unique200", "swift"),
        stat("unique200", lang="swift")[2],
    ),
    compare("Swift 1,000 行 · ms", old_stat("unique1000"), stat("unique1000")[2]),
    compare(
        "Swift 追加 40 次 · ms",
        median(sum(x["ms"]) for x in previous if x["test"] == "append"),
        median(sum(x["ms"]) for x in group("native", "append")),
    ),
    compare("10 种语言 20 行 P50 · ms", old_stat("unique20"), stat("unique20")[2]),
    compare("10 种语言 200 行 P50 · ms", old_stat("unique200"), stat("unique200")[2]),
    compare(
        "10 种语言 200 行 P95 · ms",
        p95([v for x in previous if x["test"] == "unique200" for v in x["ms"]]),
        stat("unique200", p95)[2],
    ),
    compare("100 块 × 20 行 · ms", old_batch("unique20"), batch("unique20")[2]),
    compare("100 块 × 200 行 · ms", old_batch("unique200"), batch("unique200")[2]),
    compare(
        "追加峰值增量 · MiB",
        median(
            (x["peak"] - x["base"]) / 2**20
            for x in previous
            if x["test"] == "end" and x["mode"] == "stream"
        ),
        end("peak", "stream")[2],
    ),
    compare(
        "混合峰值增量 · MiB",
        median(
            (x["peak"] - x["base"]) / 2**20
            for x in previous
            if x["test"] == "end" and x["mode"] == "blocks"
        ),
        peak[2],
    ),
]


distribution = [
    compare(lang, old_stat("unique200", lang), stat("unique200", lang=lang)[2])
    for lang in languages
]
extra = (sizes["Native"]["zip"] - sizes["Previous"]["zip"]) / 1024


def timing(test, lang):
    return median(
        next(x["ms"] for x in scan if x["test"] == test and x["lang"] == lang)
    )


stages = [
    [lang, f"{timing('scanOnly200', lang):.2f}", f"{timing('styled200', lang):.2f}"]
    for lang in languages
]
html = f"""<!DOCTYPE html><html lang="zh-CN"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>SyntaxHighlightKit · 真机性能和兼容性</title>
<style>
*{{box-sizing:border-box}}body{{margin:0;background:#f6f6f3;color:#17333a;font:16px/1.7 -apple-system,BlinkMacSystemFont,sans-serif}}
main{{max-width:1000px;margin:auto;padding:36px 5% 80px}}h1{{font-size:clamp(28px,5vw,44px);letter-spacing:-1px;line-height:1.2;margin:14px 0}}h2{{margin:40px 0 10px;font-size:23px}}p{{max-width:850px}}small,a{{color:#186453}}small{{letter-spacing:1px}}.wide{{overflow-x:auto;border:1px solid #dfe6e0;border-radius:12px}}table{{background:white;border-collapse:collapse;width:100%;font-variant-numeric:tabular-nums;font-size:14px}}td,th{{padding:10px 13px;text-align:right;white-space:nowrap}}th{{background:#e6eee9}}td{{border-top:1px solid #edf0ec}}td:first-child,th:first-child{{text-align:left}}td:nth-child(4){{color:#006853;font-weight:650}}tr:hover td{{background:#f2f8f4}}.summary{{display:grid;gap:10px;grid-template-columns:repeat(auto-fit,minmax(184px,1fr));margin-top:25px}}article{{background:#113f3b;color:white;border-radius:14px;padding:16px 20px;font-size:14px}}strong{{color:#90efd1;font-size:30px;display:block}}code{{overflow-wrap:anywhere}}details{{margin-top:14px}}summary{{cursor:pointer;color:#115b50}}@media print{{.wide{{overflow:visible}}table{{font-size:11px}}tr,h2{{break-inside:avoid}}}}
</style></head><body><main><small>2026.12.22　/　iPhone 12　·　iOS 27.2　·　Release</small>
<h1>SyntaxHighlightKit 真机对比</h1>
<p><strong>历史测量</strong>　SyntaxHighlightKit 当时仅包含 default-light 和 default-dark。当前 249 主题版尚未重测性能和包体。</p>
<p>原生 Swift 引擎按需读取 194 种语言的规则。共享字符扫描器处理简单规则，复杂规则仍用 Foundation 正则。代码直接生成带样式的文本。测试独立运行，未接入 RichTextView。</p>
<div class="summary"><article>200 行 P50 耗时减少<strong>{
    1
    - stat("unique200")[2]
    / old_stat("unique200"):.1%}</strong>共享扫描器 → 正则优化版</article>
<article>ZIP 体积变化<strong>{extra * 1024:+.0f} B</strong>相对上一版原生</article>
<article>与 11.13.0 的范围比对<strong>912 / 912</strong>指定语言，两种非法语法策略</article></div>
<h2>复杂正则优化 · 真机对照</h2>
{table(["场景", "共享扫描器版", "正则优化版", "降幅"], improvements)}
<p>两版原生引擎在同一台 iPhone 上交替运行，每版各 3 轮。5,254 条表达式中有 2,116 条走共享扫描器，分布在 193 种语言中。这个计数按每种语法的规则表统计，调用频率随输入变化。本轮优化了边界断言、运算符分支、必需符号筛选及调用和参数名的查找范围。降幅为负表示数值有所上升。百分比按未舍入的数据计算。</p>
{table(["200 行 P50 · ms", "共享扫描器版", "正则优化版", "降幅"], distribution)}
<h2>上游语料 · Mac 纯解析</h2>
{
    table(
        ["场景", "共享扫描器版", "正则优化版", "降幅"],
        [compare("912 份总耗时 · ms", corpus_time("before"), corpus_time("after"))],
    )
}
<p>Mac 另用 swiftc -O 编译两版引擎。每份输入先预热，第二次才计时。按 3 轮总耗时的中位数比较。覆盖全部 194 种语言，未计入 UIKit 渲染或读取语料的时间。两版每轮均返回 39,298 个非空标记。</p>
<details><summary>查看纯扫描与完整富文本耗时</summary><p>独立诊断进程，200 行，每种语言预热后各测 10 次，取 P50，单位为 ms。两列独立计时，完整路径包含重新扫描。</p>
{table(["语言", "纯扫描", "完整富文本"], stages)}</details>
<h2>渲染耗时 · ms</h2><p>现用版为 HighlighterSwift 3.1.0，内置 highlight.js 11.11.1。同版本 JS 保留该包装库，仅将测试副本的 JS 资源换成 11.13.0 全语言构建。原生规则同样来自 11.13.0。三组均使用 default-light、Courier 15 和严格模式。</p>
{table(columns, overall)}
<p>每组 3 轮，代码块与追加场景分别启动新进程。首次耗时为 6 次引擎初始化至拿到第一份富文本的中位数。预热 10 种语言后，每种语言各生成 10 份不同编号的代码。单次 P50 和 P95 合并 300 次调用计算。100 块总耗时取 3 轮总和的中位数。</p>
<p>重复场景每轮对同一段 Swift 调用 20 次。千行场景每轮 5 份。追加场景每 5 行对全部前缀重新高亮，直至 200 行，取 9 组总耗时的中位数。未缓存渲染结果，未测试增量解析。只测同步高亮到 NSAttributedString 的耗时，不含视图布局。</p>
<h2>分语言耗时 · 200 行 P50 · ms</h2>{table(columns, by_lang)}
<p>样例为重复的五行模板，包含中文注释或字符串。10 种语言等权，仅代表这一批工作负载。三组所有计时调用均保持源码字节不变，采样时热状态均正常。</p>
<h2>进程内存增量 · MiB</h2>{table(columns[:4], memory)}
<p>使用 task_vm_info 的 phys_footprint，峰值读取 ledger_phys_footprint_peak。各自减去创建引擎前的进程占用，保留引擎实例并取多轮中位数。数值包含框架、缓存及临时分配，不能用于单独估计 JSCore 的大小。原生缓存最多 12 种语法。</p>
<h2>解析和显示兼容性</h2>
<p>从 highlight.js 11.13.0 的 markup 和 detect 目录分别取 713 和 199 份输入，均明确传入语言。校验顺序、嵌套作用域、UTF-16 起点与长度。宽松模式共 39,298 个非空范围，严格模式遇到非法语法的 8 份回退为纯文本。两种模式在 Mac 和真机各通过 912 份。另用 4,040 份截断代码和边界输入对比优化前后，两种模式共 8,080 次输出一致。这部分仅检查回归。未测试自动识别语言。</p>
{
    table(
        ["前景色对照", "可比较样例", "完全一致", "不同的 UTF-16 位置"],
        [
            ["同版本 JS · 浅色", "912", "912", "0 / 468,081"],
            ["同版本 JS · 深色", "912", "911", "1 / 468,081"],
            ["现用版 · 浅色", "907", "688", "16,033 / 466,372"],
            ["现用版 · 深色", "907", "688", "16,033 / 466,372"],
        ],
    )
}
<p>同版本 JS 的深色差异在 YAML anchors.txt 偏移 357 的星号。JS 重复解析该输入时，字符串起点在 357 和 358 间变化。原生结果保持 357。现用版有 5 份 freedesktop 和 Odin 输入无法返回富文本，表中排除这 5 份。另测 10 种常用语言 × 2 个主题的短代码，所有 6,350 个位置与现用版一致。未逐项比较字体、段落和背景。</p>
<h2>iOS 16+ Swift Regex 与 Foundation · ms</h2>
<p>记录引擎查找下一条语法规则时的实际起点与表达式，预先构造 Swift 的 Substring 和 Foundation 的 NSRange。两边均预编译，3 轮交替计时，表中采用每轮合计的中位数。范围转换、捕获组提取、生成富文本的耗时均未计入。</p>
{
    table(
        ["输入", "查找次数", "Foundation", "Swift Regex", "Swift 耗时 ÷ Foundation"],
        regex_data,
    )
}
<p>Swift Regex 采用 Unicode 标量语义，将 ICU 的 ASCII 边界表达式转回词边界，并等价改写 Swift 标识符中的兼容字符区间。5,254 条表达式均可编译。{
    regex_row("合计")[1]
} 次首个匹配范围或未命中结果一致。这组数据只比较匹配热点，不能推算完整 Swift Regex 高亮器的性能或 194 种语言的全部语义。</p>
<h2>包体增量 · KiB</h2>{table(["相对空 UIKit 应用", "现用版", "原生 Swift"], size_rows)}
<p>同一 arm64 Release 配置，关闭签名、剥离符号，ZIP 使用 Deflate 6。相比上一版原生，ZIP 差值为 {extra * 1024:+.0f} 字节，变化很小。原生仅带两套配色，现用版带完整主题资源。文件总字节数不含文件系统分配开销，ZIP 也无法代表 App Store 下载量。原生的压缩体积略大。</p>
<h2>版本更新验证</h2>
<p>当前发行规则仍锁定在 11.13.0。另在隔离目录中用同一份 Swift 引擎和导出器生成 11.12.0 的 193 种规则，比较该版本的 766 份上游输入，宽松与严格模式均逐项通过。版本配置记录来源校验值、语料统计和 Swift 调用标记差异。该项仅验证历史版本的兼容性，不预测未来版本。</p>
<p>函数调用和参数名优化要求表达式结构符合条件。条件改变时可跳过相应优化。遇到新回调、编译结构变化或 ICU 不支持的语义仍可能需要手工适配。详见 <a href="versions.txt">两版复测记录</a>。</p>
<h2>复核材料</h2><p><a href="previous.jsonl">上一版原生数据</a>　<a href="corpus.txt">Mac 语料实测</a>　<a href="scan.jsonl">分阶段耗时</a></p>
<p><a href="samples.jsonl">真机数据</a>　<a href="sizes.json">包体数据</a>　<a href="legacy.txt">现用版差异</a>　<a href="matched.txt">同版本严格模式</a>　<a href="permissive.txt">同版本宽松模式</a>　<a href="regex.txt">正则回放</a></p>
<p>使用 Xcode 27.1 和 Swift 6.4。三组均以 xcodebuild -configuration Release 构建 arm64 真机应用，独立启动。编译日志显示基准应用、SyntaxHighlightKit 与 Swift Regex 测试启用了 -O。两组 HighlighterSwift 的 dSYM 均显示 DW_AT_APPLE_optimized 为 true。两组 JS 耗时沿用同日同设备基线。两版原生交替复测，正则回放、包体与兼容性均重新验证。设备为单台 iPhone 12，其他系统版本、复杂真实文档和超长异常输入仍需另测。</p>
</main></body></html>"""
(out / "index.html").write_text(html)
for line in improvements + distribution + memory + size_rows:
    print(*line)
