"""Run from Benchmarks/Size with XcodeGen and Xcode installed."""

import argparse
import json
import pathlib
import shutil
import subprocess
import tempfile
import zipfile


def sizes(root, package=None, stream=False, *, tree=None, highlighter=None):
    packages = {
        "SyntaxHighlightKit": {"path": str((package or pathlib.Path("../..")).resolve())}
    }
    dependencies = {"Baseline": [], "Native": [{"package": "SyntaxHighlightKit"}]}
    if highlighter or package is None:
        packages["HighlighterSwift"] = (
            {"path": str(highlighter.resolve())}
            if highlighter
            else {
                "url": "https://github.com/smittytone/HighlighterSwift.git",
                "exactVersion": "3.1.0",
            }
        )
        dependencies["Legacy"] = [
            {"package": "HighlighterSwift", "product": "Highlighter"}
        ]
    if tree:
        packages["TreeSitterHighlighting"] = {"path": str(tree.resolve())}
        dependencies["Tree"] = [{"package": "TreeSitterHighlighting"}]

    targets = {}
    for name, deps in dependencies.items():
        cfg = {
            "PRODUCT_BUNDLE_IDENTIFIER": "io.github.sizecheck." + name,
            "SWIFT_ACTIVE_COMPILATION_CONDITIONS": "NATIVE STREAM"
            if stream and name == "Native"
            else name.upper(),
            "SWIFT_VERSION": "5.0",
            "GENERATE_INFOPLIST_FILE": "YES",
            "TARGETED_DEVICE_FAMILY": "1",
            "DEAD_CODE_STRIPPING": "YES",
            "LD_GENERATE_MAP_FILE": "YES",
        }
        targets[name] = {
            "type": "application",
            "platform": "iOS",
            "sources": ["Common"],
            "settings": {"base": cfg},
            "dependencies": deps,
        }
    spec = {
        "name": "SizeCheck",
        "options": {"deploymentTarget": {"iOS": "15.0"}},
        "packages": packages,
        "targets": targets,
        "schemes": {"Matrix": {"build": {"targets": dict.fromkeys(targets, "all")}}},
    }
    shutil.copytree("Common", root / "Common")
    (root / "project.yml").write_text(json.dumps(spec))
    subprocess.run(["xcodegen", "generate"], cwd=root, check=True)
    subprocess.run(
        [
            "xcodebuild",
            "-quiet",
            "-project",
            "SizeCheck.xcodeproj",
            "-scheme",
            "Matrix",
            "-configuration",
            "Release",
            "-destination",
            "generic/platform=iOS",
            "-derivedDataPath",
            "Build",
            "CODE_SIGNING_ALLOWED=NO",
            "build",
        ],
        cwd=root,
        check=True,
    )
    result = {}
    for name in targets:
        app = root / "Build/Build/Products/Release-iphoneos" / (name + ".app")
        if name == "Tree":
            # Check live grammar entry points before stripping local symbols.
            build = (
                root
                / "Build/Build/Intermediates.noindex/SizeCheck.build/Release-iphoneos/Tree.build"
            )
            link = (
                next(build.glob("*LinkMap*"))
                .read_text()
                .split("# Dead Stripped Symbols:")[0]
            )
            symbols = {
                line.split()[-1] for line in link.splitlines() if line.startswith("0x")
            }
            queries = {path.stem for path in app.rglob("*.scm")}
            if not queries or any(
                "_tree_sitter_" + lang not in symbols for lang in queries
            ):
                raise RuntimeError("Missing live Tree-sitter grammar or query")
        subprocess.run(["xcrun", "strip", "-S", "-x", app / name], check=True)
        files = [f for f in app.rglob("*") if f.is_file()]
        archive = root / (name + ".zip")
        with zipfile.ZipFile(archive, "w", zipfile.ZIP_DEFLATED, compresslevel=6) as z:
            for f in files:
                z.write(f, "Payload/" + app.name + "/" + str(f.relative_to(app)))
        result[name] = {
            "bytes": sum(x.stat().st_size for x in files),
            "zip": archive.stat().st_size,
            "executable": (app / name).stat().st_size,
        }
    return result


def two_theme_sizes(root, package, highlighter):
    """Measure HighlighterSwift 3.1.0 with only its two Base16 default themes."""
    themes = {"default-light.css", "default-dark.css"}
    local = root / "HighlighterSwift"
    local.mkdir(parents=True)
    manifest = (highlighter / "Package.swift").read_text().splitlines()
    (local / "Package.swift").write_text(
        "".join(
            line + "\n"
            for line in manifest
            if '.copy("Assets/styles/' not in line
            or any(f'/{name}"' in line for name in themes)
        )
    )
    shutil.copytree(highlighter / "Tests", local / "Tests")
    shutil.copytree(
        highlighter / "Sources",
        local / "Sources",
        ignore=shutil.ignore_patterns("*.css"),
    )
    assets = pathlib.Path("Sources/Assets")
    for name in themes:
        css = assets / "styles" / name
        shutil.copyfile(highlighter / css, local / css)
    result = sizes(root, package, stream=True, highlighter=local)
    with zipfile.ZipFile(root / "Legacy.zip") as archive:
        expected = {name: highlighter / assets / "styles" / name for name in themes}
        expected["highlight.min.js"] = highlighter / assets / "highlight.min.js"
        files = [f for f in archive.namelist() if f.endswith((".css", ".js"))]
        if sorted(pathlib.Path(f).name for f in files) != sorted(expected):
            raise RuntimeError("Unexpected CSS or JS resources")
        for f in files:
            if archive.read(f) != expected[pathlib.Path(f).name].read_bytes():
                raise RuntimeError(f"Resource changed during packaging: {f}")
    return result


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--package",
        type=pathlib.Path,
        help="Compare a local package against the empty app",
    )
    parser.add_argument(
        "--stream", action="store_true", help="Link streaming and one-shot entry points"
    )
    parser.add_argument(
        "--tree",
        type=pathlib.Path,
        help="Also link the local TreeSitterHighlighting package",
    )
    parser.add_argument(
        "--highlighter",
        type=pathlib.Path,
        help="Also link a local HighlighterSwift package",
    )
    args = parser.parse_args()
    with tempfile.TemporaryDirectory() as temp:
        print(
            json.dumps(
                sizes(
                    pathlib.Path(temp),
                    args.package,
                    args.stream,
                    tree=args.tree,
                    highlighter=args.highlighter,
                )
            )
        )
