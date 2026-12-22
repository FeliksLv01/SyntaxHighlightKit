"""Capture actual searches by instrumenting a temporary copy of the Swift scanner."""

import json
import pathlib
import subprocess
import tempfile
import zlib

root = pathlib.Path(__file__).resolve().parents[2]
src = root / "Sources/SyntaxHighlightKit"
bench = root / "Benchmarks"
grammars = src / "Grammars"
with tempfile.TemporaryDirectory() as tmp:
    folder = pathlib.Path(tmp)
    for file in src.glob("*.swift"):
        body = file.read_text()
        if file.name == "Grammar.swift":
            lookup = 'Bundle.module.url(forResource: name, withExtension: "nh", subdirectory: "Grammars")'
            body = body.replace(
                lookup,
                'Optional(URL(fileURLWithPath: "Sources/SyntaxHighlightKit/Grammars/" + name + ".nh"))',
            )
        if file.name == "ScannerSession.swift":
            anchor = "if let scanner = characterRules[key] {"
            assert body.count(anchor) == 1
            body = body.replace(
                anchor, "searches.append([key, start])\n                " + anchor
            )
        (folder / file.name).write_text(body)
    app = (bench / "Sources/Benchmark.swift").read_text()
    main = (
        "import Foundation\n" + app[app.index("let fixtures:") : app.index("func run(")]
    )
    main += """
var searches = [[Int]]()
var records = [[String: Any]]()
let h = try NativeHighlighter()
for (name, _) in fixtures {
    for lines in [20, 200] {
        let s = sample(name, lines, 1)
        searches = []
        _ = try h.tokens(for: s, language: name, ignoreIllegals: false)
        records.append(["lang": name, "lines": lines, "text": s, "searches": searches])
    }
}
FileHandle.standardOutput.write(try JSONSerialization.data(withJSONObject: records))
"""
    (folder / "main.swift").write_text(main)
    exe = folder / "capture"
    subprocess.run(
        [
            "swiftc",
            "-O",
            "-whole-module-optimization",
            *folder.glob("*.swift"),
            "-o",
            exe,
        ],
        check=True,
    )
    traces = json.loads(subprocess.check_output([exe], cwd=root))
tables = {}
for path in sorted(grammars.glob("*.nh")):
    if path.stem == "registry":
        continue
    grammar = json.loads(zlib.decompress(path.read_bytes(), -15))
    tables[path.stem] = {k: grammar[k] for k in ("patterns", "insensitive")}
(bench / "regex.json").write_text(json.dumps(dict(tables=tables, traces=traces)))
print(len(tables), len(traces), sum(len(t["searches"]) for t in traces))
