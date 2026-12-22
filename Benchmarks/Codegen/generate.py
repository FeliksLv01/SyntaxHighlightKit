"""Generate an isolated SwiftPM package from the existing offline grammar graph."""

import argparse
import base64
import json
import os
import re
import shutil
import subprocess
import tempfile
import zlib
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
SOURCE = Path("Sources/SyntaxHighlightKit")


def literal(value):
    if value is None:
        return "nil"
    if isinstance(value, str):
        escapes = {
            '"': r"\"",
            "\\": "\\\\",
            "\n": r"\n",
            "\r": r"\r",
            "\t": r"\t",
            "\0": r"\0",
        }
        return (
            '"'
            + "".join(
                escapes.get(c, c if c.isprintable() else f"\\u{{{ord(c):x}}}")
                for c in value
            )
            + '"'
        )
    if isinstance(value, list):
        return "[" + ", ".join(map(literal, value)) + "]"
    if isinstance(value, dict):
        items = (f"{literal(k)}: {literal(v)}" for k, v in value.items())
        return "[" + (", ".join(items) or ":") + "]"
    return json.dumps(value, allow_nan=False)


def words(items):
    if not items or any("\0" in item for item in items):
        raise ValueError("Cannot encode an empty list or NUL inside a keyword")
    return "\0".join(items)


def groups(row):
    groups = {}
    for word, scope in row["words"].items():
        score = row["scores"].get(word, 1)
        groups.setdefault((scope, score), []).append(word)
    return [(k, s, words(v)) for (k, s), v in groups.items()]


def keyword_set(row):
    terms = [f"({literal(k)}, {literal(s)}, {literal(v)})" for k, s, v in groups(row)]
    return f"KeywordSet({row['pattern']}, [" + ", ".join(terms) + "])"


def rule(row):
    args = [str(row["pattern"])]
    if row["kind"] == "begin":
        args.append(str(row["mode"]))
        for key in ("retry", "relevanceOnly"):
            if key in row:
                args.append(f"{key}: {literal(row[key])}")
    elif set(row) != {"kind", "pattern"}:
        raise ValueError(row)
    return f".{row['kind']}(" + ", ".join(args) + ")"


def fields(source, name):
    body = source.split(f" {name} {{", 1)[1].split("\n}", 1)[0]
    return {
        k: t
        for names, t in re.findall(r"^    let (.+?): (.+)$", body, re.MULTILINE)
        for k in names.split(", ")
    }


def initializer(source, name):
    properties = fields(source, name)
    args = [
        f"{k}: {t}" + (" = nil" if t.endswith("?") else "")
        for k, t in properties.items()
    ]
    body = "\n".join(f"        self.{k} = {k}" for k in properties)
    marker = f"final class {name} {{"
    code = "\n    init(" + ", ".join(args) + ") {\n" + body + "\n    }\n"
    return source.replace(marker, marker + code)


def call(name, properties, row):
    extra = row.keys() - properties.keys()
    if extra:
        raise ValueError(f"Unknown {name} properties: {extra}")
    args = []
    for k, t in properties.items():
        if k not in row and t.endswith("?"):
            continue
        v = row[k]
        if k == "rules":
            value = "[" + ", ".join(map(rule, v)) + "]"
        elif t == "Action?":
            value = "." + v
        elif t == "[Scope]?":
            value = (
                "["
                + ", ".join(
                    f"Scope(group: {s['group']}, scope: {literal(s.get('scope'))})"
                    for s in v
                )
                + "]"
            )
        elif k == "requirements":
            value = literal({int(i): x for i, x in v.items()})
        elif k == "keywordSets":
            value = "[" + ", ".join(map(keyword_set, v)) + "]"
        elif k == "modes":
            value = "modes"
        elif k == "symbols":
            value = f'Set({literal(words(v))}.split(separator: "\\0").map(String.init))'
        else:
            value = literal(v)
        args.append(f"{k}: {value}")
    return name + "(" + ", ".join(args) + ")"


def generate(source, dest, variant):
    packed = variant != "direct"
    payload = bytearray()

    def read(name):
        path = source / "Grammars" / (name + ".nh")
        return json.loads(zlib.decompress(path.read_bytes(), -15))

    registry = read("registry")
    for path in source.glob("*.swift"):
        shutil.copy(path, dest)
    shutil.copy(HERE / "DSL.swift", dest)
    model = dest / "Grammar.swift"
    code, _ = model.read_text().split("func loadResource<", 1)
    code = code.replace(": Decodable {", " {").replace(", Decodable {", " {")
    for name in ["Mode", "Grammar"]:
        code = initializer(code, name)
    model.write_text(code.rstrip() + "\n")
    entry = dest / "NativeHighlighter.swift"
    code_entry = entry.read_text().replace(
        'try loadResource("registry")', "Compiled.registry()"
    )
    code_entry = code_entry.replace("try loadResource(id)", "try Compiled.grammar(id)")
    entry.write_text(code_entry)

    mode, grammar = fields(code, "Mode"), fields(code, "Grammar")
    languages = registry["languages"]
    rows = [
        "import Foundation",
        "",
        "enum Compiled {",
        "    static func registry() -> Registry {",
    ]
    rows.append(
        "        Registry("
        + ", ".join(f"{k}: {literal(v)}" for k, v in registry.items())
        + ")"
    )
    rows.extend(
        [
            "    }",
            "",
            "    static func grammar(_ id: String) throws -> Grammar {",
            "        switch id {",
        ]
    )
    if packed:
        from packed import compile_schema, compress

        shutil.copy(HERE / "Program.swift", dest)
        compile_language, reader = compile_schema(
            lambda name: fields(code, name), groups
        )
    batches = []
    if variant == "grouped":
        # Adjacent small programs share a DEFLATE window. Independent blocks
        # avoid inflating the complete 194-language registry on first use.
        for lang in languages:
            grammar = read(lang)
            data = compile_language(grammar)
            if not batches or len(batches[-1]) + len(data) > 32768:
                batches.append(bytearray())
            block = batches[-1]
            arg = f"block{len(batches) - 1}, {len(block)} ..< {len(block) + len(data)}"
            rows.append(f"        case {literal(lang)}: return try decode({arg})")
            block.extend(data)
    for i, lang in enumerate([] if batches else languages):
        if packed:
            data = compress(compile_language(read(lang)))
            if variant == "table":
                arg = f"{len(payload)} ..< {len(payload) + len(data)}"
                payload.extend(data)
            else:
                arg = literal(base64.b64encode(data).decode("ascii"))
            rows.append(f"        case {literal(lang)}: return try decode({arg})")
        else:
            rows.append(f"        case {literal(lang)}: return language{i}()")
    rows.extend(
        ["        default: throw CocoaError(.fileNoSuchFile)", "        }", "    }"]
    )
    if variant == "table":
        (dest / "Rules.nh").write_bytes(payload)
        rows.extend(
            """
    private static let table: Result<Data, Error> = Result {
        guard let url = Bundle.module.url(forResource: "Rules", withExtension: "nh") else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try Data(contentsOf: url, options: .mappedIfSafe)
    }

    private static func decode(_ range: Range<Int>) throws -> Grammar {
        let data = try table.get()
        guard range.upperBound <= data.count else { throw CocoaError(.fileReadCorruptFile) }
        var program = try Program(data.subdata(in: range))
        return try program.load()
    }""".splitlines()
        )
    elif batches:
        for i, block in enumerate(batches):
            encoded = base64.b64encode(compress(block)).decode("ascii")
            rows.append(f'    private static let block{i} = "{encoded}"')
        rows.extend(
            """
    private static func decode(_ encoded: String, _ range: Range<Int>) throws -> Grammar {
        guard let data = Data(base64Encoded: encoded) else { throw CocoaError(.fileReadCorruptFile) }
        let bytes = try (data as NSData).decompressed(using: .zlib) as Data
        guard range.upperBound <= bytes.count else { throw CocoaError(.fileReadCorruptFile) }
        var program = Program(bytes: Array(bytes[range]))
        return try program.load()
    }""".splitlines()
        )
    elif packed:
        rows.extend(
            """
    private static func decode(_ encoded: String) throws -> Grammar {
        guard let data = Data(base64Encoded: encoded) else { throw CocoaError(.fileReadCorruptFile) }
        var program = try Program(data)
        return try program.load()
    }""".splitlines()
        )
    for i, lang in enumerate([] if packed else languages):
        data = read(lang)
        rows.extend(
            [
                "",
                "    // " + lang,
                f"    private static func language{i}() -> Grammar {{",
                "        var modes = [Mode]()",
                f"        modes.reserveCapacity({len(data['modes'])})",
            ]
        )
        for m in data["modes"]:
            rows.append("        modes.append(" + call("Mode", mode, m) + ")")
        rows.append("        return " + call("Grammar", grammar, data))
        rows.append("    }")
    rows.append("}")
    if packed:
        rows.extend([""] + reader)
    path = dest / "Compiled.swift"
    path.write_text("\n".join(rows) + "\n")
    print(
        registry["version"],
        len(languages),
        "languages,",
        path.stat().st_size,
        "Swift bytes",
        flush=True,
    )
    return registry["version"]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("destination", type=Path)
    parser.add_argument("--root", type=Path, default=ROOT)
    parser.add_argument(
        "--fixtures",
        type=Path,
        help="Check Release output against these JS fixtures before publishing locally",
    )
    parser.add_argument(
        "--variant", choices=("direct", "packed", "table", "grouped"), default="direct"
    )
    args = parser.parse_args()
    target = args.destination.absolute()
    if target.exists() or target.is_symlink():
        parser.error("Use a fresh output directory")
    target.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=target.parent) as temp:
        out = Path(temp) / "package"
        (out / SOURCE).mkdir(parents=True)
        version = generate(args.root / SOURCE, out / SOURCE, args.variant)
        manifest = (args.root / "Package.swift").read_text()
        resources = (
            ', resources: [.copy("Rules.nh")]' if args.variant == "table" else ""
        )
        (out / "Package.swift").write_text(
            manifest.replace(', resources: [.copy("Grammars")]', resources)
        )
        shutil.copytree(args.root / "Tests", out / "Tests")
        for name in ("LICENSE", "NOTICE.txt", "THEME_NOTICES.md"):
            shutil.copy(ROOT / name, out)
        notes = (ROOT / "THIRD_PARTY.md").read_text()
        notes = notes.replace(
            "compressed grammar tables in `Sources/SyntaxHighlightKit/Grammars`",
            "generated grammar definitions in `Sources/SyntaxHighlightKit`",
        )
        (out / "THIRD_PARTY.md").write_text(
            re.sub(
                r"(highlight.js |highlightjs/highlight.js/tree/)\d+\.\d+\.\d+",
                lambda m: m[1] + version,
                notes,
                count=2,
            )
        )
        if args.fixtures:
            subprocess.run(
                [
                    "swift",
                    "test",
                    "-c",
                    "release",
                    "--scratch-path",
                    str(Path(temp) / "build"),
                ],
                cwd=out,
                check=True,
                env=dict(
                    os.environ, NATIVE_FIXTURES=str(args.fixtures.resolve(strict=True))
                ),
            )
        out.rename(target)


if __name__ == "__main__":
    main()
