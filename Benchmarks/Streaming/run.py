"""Run after installing the signed benchmark. Each measurement uses a fresh process."""

import argparse
import json
import os
import subprocess
import time
from pathlib import Path


class ThermalError(RuntimeError):
    pass


def run(mode):
    result = subprocess.run(
        [
            "xcrun",
            "devicectl",
            "device",
            "process",
            "launch",
            "--device",
            os.environ["DEV"],
            "--terminate-existing",
            "--console",
            os.environ["BID"],
        ],
        env=dict(os.environ, DEVICECTL_CHILD_BENCH_MODE=mode),
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        timeout=180,
        check=True,
    )
    rows = [
        json.loads(line[7:])
        for line in result.stdout.splitlines()
        if line.startswith("STREAM ")
    ]
    expected = 18 if mode.endswith("check") else 12 if mode.endswith("-once") else 14
    if len(rows) != expected or len({r["key"] for r in rows}) != expected:
        raise RuntimeError(result.stdout[-400:])
    if not mode.endswith("check"):
        if any(r["mode"] != mode for r in rows):
            raise RuntimeError("Unexpected benchmark mode")
        if any(r["thermal"] or r["thermalStart"] for r in rows):
            raise ThermalError(mode)
    return rows


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", type=Path)
    parser.add_argument("--quick", action="store_true")
    parser.add_argument(
        "--legacy", action="store_true", help="Use the stock HighlighterSwift app"
    )
    args = parser.parse_args()
    if args.quick and args.legacy:
        parser.error("--quick is a SyntaxHighlightKit smoke test")
    args.folder.mkdir(exist_ok=True, parents=True)
    modes = [
        "js-once",
        "js-full",
        "full",
        "append",
        "tree-full",
        "tree",
        "native-once",
        "tree-once",
    ]
    checks = ["check", "js-check"]
    if args.legacy:
        modes = ["legacy-once", "legacy-full"]
        checks = ["legacy-check"]
    for i in range(1 if args.quick else 3):
        offset = 0 if args.legacy else i % len(modes)
        for mode in ["append"] if args.quick else modes[offset:] + modes[:offset]:
            path = args.folder / f"{mode}-{i}.json"
            if path.exists():
                continue
            for attempt in range(4):
                try:
                    rows = run(mode)
                    break
                except ThermalError:
                    if attempt == 3:
                        raise
                    delay = 90 if mode.endswith("-full") else 35
                    print(
                        f"{mode} discarded due to thermal state, cooling for {delay} s",
                        flush=True,
                    )
                    time.sleep(delay)
            path.write_text(json.dumps(rows, separators=(",", ":")) + "\n")
            print(
                path.name,
                [(r["key"], round(sum(r["us"]) / 1000, 1)) for r in rows],
                flush=True,
            )
            if mode == "legacy-full" and i < 2:
                time.sleep(35)
            elif mode == "js-full":
                time.sleep(20)
    if not args.quick:
        for mode in checks:
            (args.folder / f"{mode}.json").write_text(
                json.dumps(run(mode), indent=2) + "\n"
            )
