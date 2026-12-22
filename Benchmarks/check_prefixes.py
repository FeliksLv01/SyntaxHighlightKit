"""Run from the package root after Tools/check.sh. Pass the previous package directory as the only argument."""

import json, subprocess, pathlib, tempfile, sys

previous = pathlib.Path(sys.argv[1]).resolve()


def source_directory(root):
    # Historical checkouts may use a different module name.
    registry = next(root.glob("Sources/*/Grammars/registry.nh"), None)
    if registry is None:
        raise SystemExit(f"No grammar registry in {root}")
    return registry.parent.parent


temp = tempfile.TemporaryDirectory()
o = pathlib.Path(temp.name)
samples = []
for row in json.load(open("Tools/fixtures.json")):
    s = row["code"]
    for p in sorted({len(s) // 5, len(s) // 2, len(s) * 4 // 5, len(s) - 1}):
        if p > 0:
            samples.append([row["name"] + "@" + str(p), row["language"], s[:p]])
for t in [
    "foo(1, bar: #selector(hi))",
    "let n = a + b; 订单 (x: 1)",
    "f(a: 1, b: method(2))",
    "x: .foo()",
    'let f = print("foo")',
    "/* an example of an English sentence TODO: title */",
    "let name = foo\u00a0 (123)",
    'actor Foo {func call(_ n: Int) { print("x") }}',
    "let s = \u0060class\u0060()",
    "foo \r\n  (bar)",
    'foo( bar: false, user: "a")',
    "rethrow(try? attempt())",
    "let v = { /* this is an extensive comment */ call(1) }()",
    'let s = "\\(message("client_id: 123"))"',
]:
    for i in range(1, len(t) + 1):
        samples.append(["swift@" + str(len(samples)), "swift", t[:i]])
(o / "cases.json").write_text(json.dumps(samples))
print("samples", len(samples), flush=True)
versions = [("before", previous), ("after", pathlib.Path.cwd())]
for name, root in versions:
    d = o / name
    d.mkdir(exist_ok=True)
    source = source_directory(root)
    for f in source.glob("*.swift"):
        s = f.read_text().replace(
            'Bundle.module.url(forResource: name, withExtension: "nh", subdirectory: "Grammars")',
            f'Optional(URL(fileURLWithPath:"{source.relative_to(root)}/Grammars/"+name+".nh"))',
        )
        (d / f.name).write_text(s)
    (d / "main.swift").write_text("""import Foundation
if CommandLine.arguments.count == 3 {
    struct Input: Decodable { let code, language: String }
    let data = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
    let cases = try JSONDecoder().decode([Input].self, from: data)
    // Warm up the current language and its embedded grammars immediately
    // before each input. Only the second pass contributes to elapsed time.
    let highlighter = try NativeHighlighter()
    var elapsed: UInt64 = 0
    var checksum = 0
    for sample in cases {
        let expected = try highlighter.tokens(for: sample.code, language: sample.language)
        let start = DispatchTime.now().uptimeNanoseconds
        let tokens = try highlighter.tokens(for: sample.code, language: sample.language)
        elapsed += DispatchTime.now().uptimeNanoseconds - start
        precondition(tokens == expected)
        checksum += tokens.count
    }
    print(cases.count, checksum, Double(elapsed) / 1e6)
    exit(0)
}
let h = try NativeHighlighter()
let cases = try JSONDecoder().decode([[String]].self, from: Data(contentsOf:URL(fileURLWithPath:CommandLine.arguments[1])))
for row in cases {
    for flag in [true, false] {
        let result = try h.tokens(for: row[2], language: row[1], ignoreIllegals: flag)
        print(row[0],flag,result.map { $0.scope + "@" + String($0.range.location) + "+" + String($0.range.length) }.joined(separator:","))
    }
}
""")
    subprocess.run(
        [
            "swiftc",
            "-O",
            "-whole-module-optimization",
            *d.glob("*.swift"),
            "-o",
            d / "compare",
        ],
        check=True,
    )
    with open(d / "results", "w") as results:
        subprocess.run(
            [d / "compare", o / "cases.json"], cwd=root, stdout=results, check=True
        )
a = (o / "before/results").read_text().splitlines()
b = (o / "after/results").read_text().splitlines()
print(len(a), len(b), sum(x != y for x, y in zip(a, b)))
if a != b:
    print([x[:64] for x, y in zip(a, b) if x != y][:10])
    raise SystemExit(1)
assert len(a) == 2 * len(samples)
print("All prefix comparisons passed")


if "--corpus" in sys.argv:
    fixture = pathlib.Path("Tools/fixtures.json").resolve()
    for i in range(3):
        for name, root in versions if i % 2 == 0 else versions[::-1]:
            values = subprocess.check_output(
                [o / name / "compare", fixture, "--corpus"], cwd=root, text=True
            )
            print("CORPUS", name, i + 1, values.strip(), flush=True)
