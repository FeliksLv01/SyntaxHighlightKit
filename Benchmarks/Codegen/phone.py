"""Measure four identically signed builds on one test iPhone."""

import argparse
import json
import os
import subprocess
from pathlib import Path


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    for variant in ("base", "direct", "packed", "table"):
        parser.add_argument("--" + variant, type=Path, required=True)
    args = parser.parse_args()
    apps = {k: v for k, v in vars(args).items() if k != "output"}
    args.output.mkdir(parents=True, exist_ok=True)
    device, bundle = os.environ["DEV"], os.environ["BID"]
    cli = ["xcrun", "devicectl", "device"]
    for index in range(4):
        variants = list(apps)
        for variant in variants[index:] + variants[:index]:
            paths = {
                mode: args.output / f"{index}-{variant}-{mode}.jsonl"
                for mode in ["languages", "blocks"]
            }
            if all(path.exists() for path in paths.values()):
                continue
            subprocess.run(
                cli + ["install", "app", "--device", device, apps[variant]],
                stdout=subprocess.DEVNULL,
                check=True,
                timeout=90,
            )
            for mode, path in paths.items():
                if path.exists():
                    continue
                env = dict(
                    os.environ,
                    DEVICECTL_CHILD_BENCH_ENGINE="native",
                    DEVICECTL_CHILD_BENCH_MODE=mode,
                )
                result = subprocess.run(
                    cli
                    + [
                        "process",
                        "launch",
                        "--device",
                        device,
                        "--terminate-existing",
                        "--console",
                        bundle,
                    ],
                    check=True,
                    text=True,
                    stdout=subprocess.PIPE,
                    env=env,
                    timeout=90,
                )
                rows = [
                    json.loads(line[6:])
                    for line in result.stdout.splitlines()
                    if line.startswith("BENCH ")
                ]
                if (
                    len(rows) != (12 if mode == "languages" else 24)
                    or rows[-1]["test"] != "end"
                ):
                    raise RuntimeError(result.stdout[-350:])
                if any(
                    r["errors"]
                    or r["mode"] != mode
                    or r["thermal"]
                    or r["thermalStart"]
                    for r in rows
                ):
                    raise RuntimeError(
                        "Unexpected errors, mode or thermal state. Repeat after cooling."
                    )
                path.write_text(
                    "".join(
                        json.dumps(dict(r, variant=variant, round=index + 1)) + "\n"
                        for r in rows
                    )
                )
                print(path.name, round(rows[-1]["firstMS"], 3), flush=True)


if __name__ == "__main__":
    main()
