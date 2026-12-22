import json, os, pathlib, subprocess, sys

control = "--control" in sys.argv
root = pathlib.Path("records")
root.mkdir(exist_ok=True)
schedule = (
    ["js13-blocks", "js13-stream"]
    if control
    else ["js-blocks", "native-blocks", "js-stream", "native-stream"]
)
if "--native" in sys.argv:
    schedule = ["native-blocks", "native-stream"]
paired = "--compare" in sys.argv
if paired:
    schedule = ["previous-blocks", "native-blocks", "previous-stream", "native-stream"]
    installed = None
for n in range(3):
    for name in schedule if n % 2 == 0 else schedule[::-1]:
        engine, mode = name.split("-")
        path = root / f"{n + 1}-{name}.jsonl"
        if path.exists():
            continue
        runtime = "native" if paired else ("js" if control else engine)
        if paired and installed != engine:
            app = os.environ["PREVIOUS_APP" if engine == "previous" else "CURRENT_APP"]
            subprocess.run(
                [
                    "xcrun",
                    "devicectl",
                    "device",
                    "install",
                    "app",
                    "--device",
                    os.environ["DEV"],
                    app,
                ],
                check=True,
                stdout=subprocess.DEVNULL,
            )
            installed = engine
        env = dict(
            os.environ,
            DEVICECTL_CHILD_BENCH_ENGINE=runtime,
            DEVICECTL_CHILD_BENCH_MODE=mode,
        )
        p = subprocess.run(
            [
                "xcrun",
                "devicectl",
                "device",
                "process",
                "launch",
                "--device",
                env["DEV"],
                "--terminate-existing",
                "--console",
                env["BID"],
            ],
            env=env,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            timeout=120,
        )
        rows = [
            json.loads(l[6:]) for l in p.stdout.splitlines() if l.startswith("BENCH ")
        ]
        assert (
            len(rows) == (24 if mode == "blocks" else 4)
            and all(x["engine"] == runtime and x["mode"] == mode for x in rows)
            and rows[-1]["test"] == "end"
        ), (name, len(rows), p.stdout[-350:])
        path.write_text(
            "".join(
                json.dumps(dict(x, round=n + 1, engine=engine)) + "\n" for x in rows
            )
        )
        last = rows[-1]
        print(
            path,
            last["errors"],
            last["thermal"],
            round(last["firstMS"], 2),
            round((last["peak"] - last["base"]) / 1048576, 2),
            flush=True,
        )
