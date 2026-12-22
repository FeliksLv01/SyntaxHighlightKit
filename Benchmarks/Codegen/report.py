"""Summarize the four-way Release experiment. Run with the output of phone.py."""

import argparse
import json
import math
from pathlib import Path
from statistics import median

NAMES = {
    "base": "现有压缩 JSON",
    "direct": "直接生成 Swift",
    "packed": "Swift 内嵌紧凑表",
    "table": "Swift + 单独规则表",
}
HERE = Path(__file__).resolve().parent
OUT = HERE / "Results"


def summary(folder, variant):
    rows = [
        json.loads(line)
        for p in sorted(folder.glob(f"*-{variant}-*.jsonl"))
        for line in p.read_text().splitlines()
    ]
    ends = [r for r in rows if r["test"] == "end"]
    assert len(rows) == 144 and len(ends) == 8
    assert all(
        r["variant"] == variant
        and not (r["errors"] or r["thermal"] or r["thermalStart"])
        for r in rows
    )
    rounds = range(1, 5)
    assert {(r["round"], r["mode"]) for r in ends} == {
        (i, m) for i in rounds for m in ("languages", "blocks")
    }

    def times(test, lang=None, index=None):
        return [
            v
            for r in rows
            if r["test"] == test
            and (not lang or r["lang"] == lang)
            and (not index or r["round"] == index)
            for v in r["ms"]
        ]

    warm = times("unique200")
    assert len(warm) == 400
    return {
        "init": [r["initMS"] for r in ends],
        "first": [r["firstMS"] for r in ends],
        "other": times("firstLanguage"),
        "short": times("unique20"),
        "warm": warm,
        "swift": times("unique200", "swift"),
        "long": times("unique1000", "swift"),
        "batch": [sum(times("unique200", index=i)) for i in rounds],
        "peak": [
            (r["peak"] - r["base"]) / 2**20 for r in ends if r["mode"] == "blocks"
        ],
    }


def render(data, size):
    variants = list(NAMES)

    def row(label, values, digits=2):
        cells = "".join(f"<td>{v:,.{digits}f}</td>" for v in values)
        return f"<tr><th>{label}</th>{cells}</tr>"

    def table(rows):
        header = "".join(f"<th>{title}</th>" for title in NAMES.values())
        return f"<div><table><thead><tr><th>测量项</th>{header}</tr></thead><tbody>{''.join(rows)}</tbody></table></div>"

    def metric(k, f=median):
        return [f(data[name][k]) for name in variants]

    def delta(k):
        return [(size[name][k] - size["Baseline"][k]) / 1024 for name in variants]

    zip_kib = delta("zip")
    first = metric("first")
    sizes = table(
        [
            row("ZIP 增量 · KiB", zip_kib, 1),
            row("ZIP 增量变化 · %", [100 * (n / zip_kib[0] - 1) for n in zip_kib], 1),
            row("未压缩增量 · KiB", delta("bytes"), 1),
        ]
    )
    timing = table(
        [
            row("初始化及字体准备 · ms", metric("init")),
            row("首次 Swift 20 行 · ms", first),
            row("其余 9 种语言首次使用 · ms", metric("other")),
            row("预热后 20 行 P50 · ms", metric("short"), 3),
            row("预热后 200 行 P50 · ms", metric("warm"), 3),
            row(
                "预热后 200 行 P95 · ms",
                metric("warm", lambda xs: sorted(xs)[math.ceil(0.95 * len(xs)) - 1]),
                3,
            ),
            row("Swift 200 行 · ms", metric("swift")),
            row("Swift 1,000 行 · ms", metric("long")),
            row("100 块 × 200 行 · ms", metric("batch")),
            row("混测峰值增量 · MiB", metric("peak")),
        ]
    )
    return f"""<!doctype html>
<html lang="zh-CN"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>SyntaxHighlightKit · Swift 代码生成实验</title>
<style>
*{{box-sizing:border-box}}body{{margin:0;background:#f7f7f4;color:#182f33;font:16px/1.75 -apple-system,sans-serif}}
main{{max-width:1050px;margin:auto;padding:44px 5% 72px}}h1,h2{{line-height:1.3}}h1{{font-size:clamp(28px,5vw,44px)}}h2{{margin-top:40px;font-size:23px}}small,a{{color:#006855}}p{{max-width:850px}}
div{{overflow:auto;border:1px solid #dbe0dd;border-radius:12px}}table{{width:100%;border-collapse:collapse;background:white;font-size:14px;font-variant-numeric:tabular-nums}}th,td{{text-align:right;padding:10px 12px;white-space:nowrap}}th:first-child{{text-align:left}}thead{{background:#e1ebe6}}tbody tr{{border-top:1px solid #edf0ed}}
tr:hover td{{background:#f5faf7}}td:nth-child(4){{color:#006855;font-weight:650}}section{{display:flex;gap:12px;flex-wrap:wrap}}article{{flex:1 1 200px;background:#113f3b;color:white;border-radius:12px;padding:16px 20px;font-size:14px}}strong{{display:block;color:#95efd0;font-size:30px}}
</style></head><body><main>
<small>2026.12.22　 /　 iPhone 12　·　iOS 27.2　·　Release　·　highlight.js 11.13.0</small>
<h1>把 194 种语法编译成 Swift</h1>
<p><strong>历史测量</strong>　SyntaxHighlightKit 当时仅包含 default-light 和 default-dark。当前 249 主题版尚未重测性能和包体。</p>
<p>三种生成方式共享同一套扫描器和 ICU 正则。直接生成版逐条构造状态与规则。紧凑版由脚本生成二进制格式及对应的 Swift 读取代码，按语言解压。内嵌版用 Base64 保存到 Swift 字符串，独立表版把压缩数据合到一个 Rules.nh 文件。</p>
<section><article>内嵌版 ZIP 增量减少<strong>{zip_kib[0] - zip_kib[2]:.1f} KiB</strong>相对现有压缩 JSON 版</article>
<article>内嵌版首次高亮耗时减少<strong>{100 * (1 - first[2] / first[0]):.1f}%</strong>包含初始化和首段渲染</article>
<article>两版上游语料<strong>1,678 / 1,678</strong>每种生成方式均通过</article></section>
<h2>包体积</h2>{sizes}
<p>相同 iOS 15+ 最小应用，Release arm64，移除调试和本地符号，扣除空应用。ZIP 使用相同压缩级别，未签名。未压缩值为文件字节总和，均非 App Store 实际下载或安装大小。</p>
<h2>首次使用和预热后表现</h2>{timing}
<p>真机轮换安装四版，共 4 轮，每版 8 个新进程。首次高亮包含引擎初始化、字体准备及首次渲染，不含进程启动。其余语言按首次渲染分别取样。混测每轮 10 种语言，各 10 份不同文本。除 P95 外取中位数。内存为混测进程的物理占用峰值减去初始化前占用。</p>
<p>两种紧凑版都跳过运行时 JSON 解析。预热后的核心扫描工作仍相同。短文本和大批量渲染存在波动，不能由首次加载的改善推断持续渲染会加快。</p>
<h2>升级验证</h2>
<p>三种生成格式分别通过 highlight.js 11.12.0 的 766 例和 11.13.0 的 912 例。macOS Release 逐项核对严格和宽松模式下的 UTF-16 范围、作用域及顺序。未复测全部主题的颜色。清空测试基准后，内嵌版用两个版本的 JS 重建候选基准，结果均与已审核记录相同。</p>
<p><a href="sizes.json">应用字节数</a>　<a href="samples.json">真机原始计时与分轮汇总</a>　<a href="checks.txt">版本验证日志</a></p>
</main></body></html>"""


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("records", nargs="?", type=Path)
    args = parser.parse_args()
    samples = OUT / "samples.json"
    if args.records:
        result = {name: summary(args.records, name) for name in NAMES}
        samples.write_text(json.dumps(result, separators=(",", ":")) + "\n")
    (OUT / "index.html").write_text(
        render(
            json.loads(samples.read_text()),
            json.loads((OUT / "sizes.json").read_text()),
        )
    )
