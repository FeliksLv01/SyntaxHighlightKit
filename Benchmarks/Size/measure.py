"""Run from Benchmarks/Size with XcodeGen and Xcode installed."""

import json
import pathlib
import shutil
import subprocess
import tempfile
import zipfile


def sizes(root):
    targets = {}
    for name in ["Baseline", "Legacy", "Native"]:
        cfg = dict(
            PRODUCT_BUNDLE_IDENTIFIER="io.github.sizecheck." + name,
            SWIFT_ACTIVE_COMPILATION_CONDITIONS=name.upper(),
            SWIFT_VERSION="5.0",
            GENERATE_INFOPLIST_FILE="YES",
            TARGETED_DEVICE_FAMILY="1",
            DEAD_CODE_STRIPPING="YES",
        )
        dependencies = {
            "Baseline": [],
            "Legacy": [dict(package="HighlighterSwift", product="Highlighter")],
            "Native": [dict(package="NativeHighlight")],
        }
        targets[name] = dict(
            type="application",
            platform="iOS",
            sources=["Common"],
            settings=dict(base=cfg),
            dependencies=dependencies[name],
        )
    package = pathlib.Path("../..").resolve()
    packages = dict(
        HighlighterSwift=dict(
            url="https://github.com/smittytone/HighlighterSwift.git",
            exactVersion="3.1.0",
        ),
        NativeHighlight=dict(path=str(package)),
    )
    spec = dict(
        name="SizeCheck",
        options={"deploymentTarget": {"iOS": "15.0"}},
        packages=packages,
        targets=targets,
        schemes={"Matrix": {"build": {"targets": dict.fromkeys(targets, "all")}}},
    )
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
        subprocess.run(["xcrun", "strip", "-S", "-x", app / name], check=True)
        files = [f for f in app.rglob("*") if f.is_file()]
        archive = root / (name + ".zip")
        with zipfile.ZipFile(archive, "w", zipfile.ZIP_DEFLATED, compresslevel=6) as z:
            for f in files:
                z.write(f, "Payload/" + app.name + "/" + str(f.relative_to(app)))
        result[name] = dict(
            bytes=sum(x.stat().st_size for x in files), zip=archive.stat().st_size
        )
    return result


with tempfile.TemporaryDirectory() as temp:
    print(json.dumps(sizes(pathlib.Path(temp))))
