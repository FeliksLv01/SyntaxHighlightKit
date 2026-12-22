"""Rebuild the recorded iPhone 12 Release report from Results/."""

import json
import math
from pathlib import Path
from statistics import median

out = Path(__file__).resolve().parent / "Results"
single = ["native-once", "tree-once", "js-once", "legacy-once"]
single_labels = ["Native", "Tree-sitter", "JS 11.13", "JS 11.11"]
engines = ["full", "append", "tree-full", "tree", "js-full", "legacy-full"]
labels = [
    "Native 全量",
    "Native 增量",
    "Tree 全量",
    "Tree 增量",
    "JS 11.13",
    "JS 11.11",
]
big = "swift-200-3"
plain = "swift-plain-3"


def load(name):
    return json.loads((out / f"{name}.json").read_text())


checks = load("check")
counts = {r["key"]: r["n"] for r in checks}
cases = [k for k in counts if k.endswith("-40-3")]
blocks = [big, plain, *cases]
series = {k for k in counts if "-edge-" not in k}
assert len(cases) == 10 and len(series) == 14 and len(counts) == 18
assert sum(counts.values()) == 4495
assert all(
    r["finishJS"]
    and r["diff"] == ({"treeStyle": 16} if r["key"] == "python-edge-1" else {})
    for r in checks
)
records = {}
for engine in single + engines:
    records[engine] = []
    for i in range(3):
        rows = load(f"{engine}-{i}")
        indexed = {r["key"]: r for r in rows}
        assert len(indexed) == len(rows)
        assert set(indexed) == (set(blocks) if engine in single else series)
        for k, r in indexed.items():
            assert not (r["thermal"] or r["thermalStart"]) and r["mode"] == engine
            assert len(r["us"]) == (30 if engine in single else counts[k])
            assert all(v >= 0 for v in r["us"]) and sum(r["us"]) > 0
            assert r["peak"] >= r["base"] > 0
        records[engine].append(indexed)
for k in blocks:
    assert len({r[k]["bytes"] for e in single for r in records[e]}) == 1


def table(header, rows):
    return (
        '<div class="report-panel"><table><thead><tr>'
        + "".join(f"<th>{h}</th>" for h in header)
        + "</tr></thead><tbody>"
        + "".join(
            "<tr>" + "".join(f"<td>{x}</td>" for x in row) + "</tr>" for row in rows
        )
        + "</tbody></table></div>"
    )


def p95(values):
    return sorted(values)[math.ceil(0.95 * len(values)) - 1]


def name(key):
    if key == big:
        return "Swift 200 行"
    if key == plain:
        return "Swift 40 行少标点"
    return key.split("-")[0] + " 40 行"


def once(engine, keys, statistic=median):
    # One cycle paints each code block once. Sum within a cycle before taking percentiles.
    return (
        statistic(
            [
                sum(run[k]["us"][i] for k in keys)
                for run in records[engine]
                for i in range(30)
            ]
        )
        / 1000
    )


def single_row(label, keys, statistic):
    values = [once(e, keys, statistic) for e in single]
    return [
        label,
        *[f"{v:.3f}" for v in values],
        f"{values[2] / values[0]:.2f}×",
        f"{values[3] / values[0]:.2f}×",
    ]


def single_table(statistic):
    return table(
        ["完整输入", *single_labels, "11.13 / Native", "11.11 / Native"],
        [single_row(name(k), [k], statistic) for k in blocks]
        + [single_row("10 种各 40 行", cases, statistic)],
    )


def total(keys):
    return [
        median(sum(sum(r[k]["us"]) for k in keys) for r in records[e]) / 1000
        for e in engines
    ]


def timing(label, keys):
    return [
        label,
        f"{sum(counts[k] for k in keys):,}",
        *[f"{v:,.2f}" for v in total(keys)],
    ]


def times(e):
    return [v for r in records[e] for v in r[big]["us"]]


def peak(e):
    return median(
        max(r["peak"] - r["base"] for r in run.values()) / 2**20 for run in records[e]
    )


def chart(title, count):
    series = []
    for engine in engines[:count]:
        runs = [r[big]["us"] for r in records[engine]]
        series.append(
            [
                median(v for r in runs for v in r[i : i + 15]) / 1000
                for i in range(0, counts[big], 15)
            ]
        )
    step = math.ceil(max(map(max, series)) / 4)
    grid = "".join(
        f'<path d="M50 {226 - i * 50} H770" stroke="#e4ebe9"/>'
        f'<text x="20" y="{231 - i * 50}">{i * step}</text>'
        for i in range(5)
    )
    lines, legend = [], []
    for label, values, color in zip(labels, series, colors):
        points = " ".join(
            f"{50 + 720 * i / (len(values) - 1):.1f},{226 - v * 50 / step:.1f}"
            for i, v in enumerate(values)
        )
        dash = ' stroke-dasharray="6 4"' if label == "JS 11.11" else ""
        lines.append(
            f'<polyline points="{points}" fill="none" stroke="{color}" stroke-width="2.5"{dash}/>'
        )
        legend.append(
            f'<span style="color:{color}">{"┄" if dash else "●"} {label}</span>'
        )
    return f"""<figure class="report-panel"><figcaption>{title}　·　每 15 次更新取三轮中位数　·　毫秒</figcaption>
<svg viewBox="0 0 800 266" role="img" aria-label="{title}">
{grid}{"".join(lines)}
<text x="48" y="250">第 1 次</text><text x="380" y="250">第 572 次</text><text x="696" y="250">第 1,143 次</text></svg>
<figcaption class="legend">{"".join(legend)}</figcaption></figure>"""


def js_check(key, version):
    rows = load(key + "-check")
    assert {r["key"]: r["n"] for r in rows} == counts and len(rows) == len(counts)
    assert all(r["legacy"] == (key == "legacy") for r in rows)
    failures = [
        sum(r[field] for r in rows) for field in ("missing", "changed", "color")
    ]
    return [
        version,
        *failures,
        f"{sum(counts.values()) - sum(failures):,} / 4,495",
        f"{sum(r['finalEqual'] for r in rows)} / 18",
    ]


headers = ["输入与步长", "次数", *labels]
swift = ["swift-40-1", "swift-40-3", "swift-40-7", big, plain]
names = [
    "40 行 · 1 字符",
    "40 行 · 3 字符",
    "40 行 · 7 字符",
    "200 行 · 3 字符",
    "少标点 · 3 字符",
]
per_call = [
    [label, *[f"{fn(times(e)) / 1000:.3f}" for e in engines]]
    for label, fn in [("P50", median), ("P95", p95), ("最大值", max)]
]
per_call.append(
    [
        "超过 16.67 ms",
        *[f"{sum(us > 16670 for us in times(e)) / len(times(e)):.1%}" for e in engines],
    ]
)
per_call.append(
    [
        "结束操作",
        *[
            f"{median(r[big]['finishUS'] for r in records[e]) / 1000:.3f}"
            if e in ("append", "tree")
            else "—"
            for e in engines
        ],
    ]
)
memory = [
    [label, f"{peak(one):.2f}", f"{peak(full):.2f}", f"{peak(inc):.2f}" if inc else "—"]
    for label, one, full, inc in zip(
        single_labels,
        single,
        ["full", "tree-full", "js-full", "legacy-full"],
        ["append", "tree", None, None],
    )
]
sizes = load("sizes")


def size_delta(build, target, field="zip"):
    group = sizes[build]
    delta = group[target][field] - group["Baseline"][field]
    assert delta > 0
    return delta / 1024


variants = [
    ("Native · 分组 DSL", 194, "grouped", "Native"),
    ("Native · 逐语言内嵌", 194, "packed", "Native"),
    ("Native · 默认资源包", 194, "resources", "Native"),
    ("HighlighterSwift · JS 11.11 · 双主题", 192, "legacyTwo", "Legacy"),
    ("HighlighterSwift · JS 11.13 · 双主题", 194, "matchedTwo", "Legacy"),
    ("HighlighterSwift · JS 11.11 · 全部主题", 192, "grouped", "Legacy"),
    ("HighlighterSwift · JS 11.13 · 全部主题", 194, "packed", "Legacy"),
    ("Tree-sitter · 0.1.1", 10, "grouped", "Tree"),
]
grouped_zip = size_delta("grouped", "Native")
two_zip = size_delta("legacyTwo", "Legacy")
matched_zip = size_delta("matchedTwo", "Legacy")
matched_native_zip = size_delta("matchedTwo", "Native")
matched_bytes = size_delta("matchedTwo", "Legacy", "bytes")
native_bytes = size_delta("matchedTwo", "Native", "bytes")
legacy_zip = size_delta("grouped", "Legacy")
tree_zip = size_delta("grouped", "Tree")
max_zip = max(size_delta(build, target) for _, _, build, target in variants)
size_rows = []
for label, languages, build, target in variants:
    compressed = size_delta(build, target)
    size_rows.append(
        [
            label,
            languages,
            f'<span class="size-bar {target.lower()}" style="width:{compressed / max_zip:.3%}"></span>{compressed:,.1f}',
            f"{size_delta(build, target, 'bytes'):,.1f}",
            f"{size_delta(build, target, 'executable'):,.1f}",
        ]
    )


metrics = total([big])
mix = total(cases)
one = [once(e, [big]) for e in single]
faster = sum(once(single[0], [k]) < once(single[2], [k]) for k in cases)
tree_faster = [name(k) for k in blocks if once(single[1], [k]) < once(single[0], [k])]
colors = ["#786388", "#007d62", "#3564ab", "#b55e1b", "#c93252", "#783812"]
links = "　".join(
    f'<a href="{p.name}">{p.name}</a>' for p in sorted(out.glob("*.json"))
)
html = f"""<!doctype html><html lang="zh-CN"><head>
<meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>SyntaxHighlightKit · 全量与流式高亮对比</title>
<style>
body{{margin:0;background:#f6f7f3;color:#16343b;font:16px/1.7 -apple-system,sans-serif}}
main,main *{{box-sizing:border-box}}
main{{max-width:1130px;margin:auto;padding:36px 5% 88px}}
h1{{font-size:clamp(26px,4.5vw,44px);line-height:1.3;margin:16px 0}}
h2{{font-size:24px;margin:42px 0 12px;line-height:1.4}}
h3{{margin:25px 0 10px;font-size:18px}}
a,small{{color:#126955}}p{{max-width:860px}}
nav{{display:flex;gap:8px 22px;flex-wrap:wrap;font-size:15px;margin:20px 0}}
section{{display:grid;gap:10px;grid-template-columns:repeat(auto-fit,minmax(min(230px,100%),1fr))}}
article{{background:#133f3d;color:#fff;padding:18px;border-radius:12px;font-size:14px}}
article strong{{display:block;font-size:30px;color:#95efd2}}
.report-panel{{background:white;border:1px solid #dce6e1;overflow:auto;border-radius:12px;margin:12px 0}}
figcaption{{text-align:center;padding:12px 8px 0;font-size:14px}}
figure svg{{display:block;min-width:530px;width:100%;font-size:13px;fill:#58716f}}
table{{width:100%;font-size:14px;border-collapse:collapse;font-variant-numeric:tabular-nums}}
td,th{{text-align:right;white-space:nowrap;padding:10px 12px;border-bottom:1px solid #eef1f0}}
th{{background:#e7eee9}}td:first-child,th:first-child{{text-align:left;position:sticky;left:0}}
td:first-child{{background:white}}tr:hover td{{background:#f1f8f5}}
details{{padding-top:10px}}summary{{cursor:pointer;color:#126955}}
details a{{display:inline-block}}.legend{{display:flex;flex-wrap:wrap;justify-content:center;gap:5px 22px;padding:0 0 14px}}
.size-bar{{display:block;position:absolute;bottom:4px;left:0;height:4px;border-radius:2px;background:#007d62}}
.size-bar.legacy{{background:#c93252}}.size-bar.tree{{background:#3564ab}}
#size-table td:nth-child(3){{position:relative;padding-bottom:13px;min-width:122px;font-weight:600}}
</style></head><body><main>
<small>2026.12.22　 /　 iPhone 12 · iOS 27.2 · Release · 三轮实测</small>
<h1>整段高亮和逐次追加，分别要多久？</h1>
<p><strong>历史测量</strong>　SyntaxHighlightKit 当时仅包含 default-light 和 default-dark。当前 249 主题版尚未重测性能和包体。</p>
<p>用同一段 200 行 Swift 对比两种阅读场景。打开已有代码只高亮一次。流式输出每次收到 3 个字符，共刷新 1,143 次，每次都返回完整富文本。</p>
<section>
<article>整段一次 · Native 全量 P50<strong>{one[0]:.2f} ms</strong>同版本 JS 为 {one[2]:.2f} ms，耗时 {one[2] / one[0]:.2f} 倍</article>
<article>逐次追加 · Native 增量累计<strong>{metrics[1]:,.1f} ms</strong>Native 逐次全量为 {metrics[0]:,.1f} ms</article>
<article>逐次追加 · JS 11.13 累计<strong>{metrics[4] / 1000:.2f} s</strong>耗时为 Native 增量的 {metrics[4] / metrics[1]:.2f} 倍</article>
</section>
<nav><a href="#once">整段全量</a><a href="#stream">流式对比</a><a href="#memory">内存</a><a href="#compat">兼容性</a><a href="#size">包体</a><a href="#method">方法与数据</a></nav>
<p>Native 为 SyntaxHighlightKit，Tree 为 TreeSitterHighlighting。两列 JS 均通过 HighlighterSwift 3.1.0 调用 JavaScriptCore。11.11 是自带的 11.11.1，11.13 是仅将 JS 资源替换为 11.13.0 的对照版，与 Native 的语法来源一致。</p>
<h2 id="once">01　完整代码一次高亮</h2>
<p>每个代码块预热后独立全量渲染 90 次。下表为单次 P50，单位毫秒。最右两列为 JS 耗时除以 Native 耗时，大于 1 表示 Native 更快。十种语言合计按每次循环内的十次调用求和，再取分位数。</p>
{single_table(median)}
<details><summary>查看完整代码的单次 P95 · ms</summary>{single_table(p95)}</details>
<p>10 种语言的 40 行样例中，Native 在 {faster} 种上快于同版本 JS。Tree-sitter 整段 P50 更快的样例为{"、".join(tree_faster) or "无"}。两套引擎使用不同语法和渲染规则。</p>
<h2 id="stream">02　流式输入，每次都更新</h2>
<p>全量列每次都从头处理已收到的全部代码，增量列复用上次状态。两个 JS 版本均逐次全量。以下为整次流式输出的累计耗时，不含结束操作，单位毫秒。</p>
<h3>Swift 不同长度与追加步长</h3>
{table(headers, [timing(n, [k]) for n, k in zip(names, swift)])}
<details><summary>查看 Swift 200 行的三轮累计耗时 · ms</summary>
{table(["轮次", *labels], [[f"第 {i + 1} 轮", *[f"{sum(records[e][i][big]["us"]) / 1000:,.2f}" for e in engines]] for i in range(3)])}
</details>
<p>Swift 200 行，同版本 JS 逐次全量耗时为 Native 逐次全量的 {metrics[4] / metrics[0]:.2f} 倍。Native 复用状态后，又将自身累计耗时降低了 {(1 - metrics[1] / metrics[0]) * 100:.1f}%。这两部分一起构成卡片里的 {metrics[4] / metrics[1]:.2f} 倍差距。</p>
<h3>10 种语言各 40 行，每次 3 个字符</h3>
{table(["语言", *headers[1:]], [timing(k.split("-")[0], [k]) for k in cases] + [timing("总计", cases)])}
<p>十种语言累计，JS 11.13 全量、Tree-sitter 增量分别耗时为 Native 增量的 {mix[4] / mix[1]:.2f}、{mix[3] / mix[1]:.2f} 倍。</p>
<h3>Swift 200 行，每次更新要多久？</h3>
{table(["单次 · ms", *labels], per_call)}
<p>16.67 ms 仅作为 60 Hz 一帧的时间参考，超时比例不等于界面掉帧率。结束时 Native 增量会额外重算最终标记，Tree-sitter 增量释放节点。两者单列耗时。全量模式没有结束操作。</p>
{chart("全部方案的单次延迟", 6)}
<details><summary>放大查看 Native 与 Tree-sitter 的单次延迟</summary>{chart("Native 与 Tree-sitter", 4)}</details>
<h2 id="memory">03　进程物理内存峰值增量 · MiB</h2>
{table(["引擎", "整段一次", "流式逐次全量", "流式增量"], memory)}
<p>每种模式独立启动进程，读取全场景物理内存峰值，减去输入载入后、引擎创建前的当前占用，三轮取中位数。包含引擎初始化、预热、缓存和富文本。整段列覆盖 12 个代码块的循环，流式列覆盖 14 组输入。这些数值不能直接当成单个代码块或 JSCore 本身的内存。</p>
<h2 id="compat">04　逐前缀兼容性</h2>
<p>真机独立验证 18 个输入的 4,495 个前缀。Native 增量与自身全量的标记和富文本全部一致，二者的标记范围、顺序、作用域均匹配 highlight.js 11.13.0 的输出。</p>
{table(["与 Native 比较", "无结果", "原文变化", "前景色不同", "前缀一致", "最终输入一致"], [js_check("js", "JS 11.13"), js_check("legacy", "JS 11.11")])}
<p>按 UTF-8 核对原文，再按 UTF-16 逐位置比较 default-light 前景色。表中计数按前缀统计，未比较字体与段落属性。18 组输入包含不同步长及未闭合字符串、嵌套注释、表情等边界样例。</p>
<p>Tree-sitter 的增量与自身全量有 4,479 个前缀富文本一致。Python 三引号样例从第 36 次追加起有 16 个差异，首次前景色差异的 UTF-16 偏移为 34。Tree-sitter 使用独立主题，未与其他引擎逐色比较。</p>
<p>macOS Release 另测 139 个上游样例的 18,075 个三字符前缀，Native 增量与全量标记一致。当前仅 10 种语言支持增量恢复。嵌套结构、未闭合长字符串等仍可能触发长距离回扫。</p>
<h2 id="size">05　接入后，应用会增加多大？</h2>
<p>同为 194 种语言、两套配色，HighlighterSwift 的 ZIP 更小。Native 分组 DSL 版的 ZIP 多 <b>{matched_native_zip - matched_zip:.1f} KiB（{matched_native_zip / matched_zip - 1:.1%}）</b>，未压缩时少 <b>{matched_bytes - native_bytes:.1f} KiB（{1 - native_bytes / matched_bytes:.1%}）</b>。</p>
<p>HighlighterSwift 3.1.0 自带的 JS 11.11.1 仅保留双主题后，ZIP 从 {legacy_zip:.1f} 降到 {two_zip:.1f} KiB，减少 {1 - two_zip / legacy_zip:.1%}。此时 Native 分组 DSL 版的 ZIP 多 {size_delta("legacyTwo", "Native") - two_zip:.1f} KiB。</p>
<p>下表均为相对空应用的增量，单位 KiB。横条表示 ZIP 增量。主程序已计入未压缩总量。</p>
<div id="size-table">{table(["接入方案", "语言数", "ZIP 增量", "未压缩增量", "其中主程序"], size_rows)}</div>
<p>Native 分组 DSL 把规则编入主程序。默认资源包单独携带压缩规则文件，未压缩总量更小，打成 ZIP 后反而更大。Tree-sitter 的 10 种语法均已链接，ZIP 增量比 Native 分组 DSL 多 {(tree_zip - grouped_zip) / 1024:.2f} MiB。</p>
<details><summary>主题裁剪、构建与压缩方法</summary>
<p>HighlighterSwift 各版本保留全部主题时均含 249 个 CSS 文件。双主题版在临时 Swift Package 副本中仅保留 default-light.css 和 default-dark.css，重新构建并核对两个 CSS 和 JS 脚本的字节内容。两组各自保留原有的语言集合。本次测试的 Native 构建自带这两套配色。双主题实验仅测包体，前面的性能与兼容性数据沿用完整主题包的实测。</p>
<p>用同一份最小 UIKit 应用分别构建空应用和各引擎版本。Xcode 27.1，iOS 15 起，Release，arm64，关闭签名，开启无用代码剔除。Native 和 Tree-sitter 同时保留全量与增量入口。对主程序执行 strip -S -x 后，统计 .app 全部文件并按 Payload 结构用 DEFLATE 等级 6 压缩，分别扣除同组空应用。这里只计算随应用分发的文件，不计模拟器架构和开发依赖。ZIP 用于统一比较，实际商店下载量和设备安装占用会有差异。</p>
<a href="sizes.json">查看各组应用及空应用的原始字节数</a></details>
<h2 id="method">06　方法与原始数据</h2>
<p>Xcode 27.1，iPhone 12，iOS 27.2，Release。Native 使用分组 DSL。两组 JS 与 Native 按指定语言高亮，开启 ignoreIllegals，计时用 default-light 和 Courier 15。JS 包含 JSCore 调用与 HTML 转富文本。TreeSitterHighlighting 0.1.1 使用 highlightJS 主题，全量不传 nodeID，增量复用同一个 nodeID。结果缓存容量为 1，完整输入轮换 12 个不同代码块，避开结果缓存命中。</p>
<p>每种模式跑三轮，各轮均独立启动。原版 JS 使用单独构建。丢弃热状态异常的计时，降温后重测。保留的计时起止热状态均正常。预热后从调用高亮 API 计时到拿到完整富文本，不含外部拼接、UI 排版与绘制。逐次核对原文字节。累计耗时先逐轮求和后取中位数，单次分位数合并三轮。仅代表本机和这批模板，不能单独推断底层解析器性能。</p>
<details><summary>原始计时、校验结果及回归记录</summary>{links}　<a href="checks.txt">上游回归</a></details>
</main></body></html>"""
(out / "index.html").write_text(html)
