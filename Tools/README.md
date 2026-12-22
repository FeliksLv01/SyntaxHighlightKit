# Development tools

[Package usage](../README.md) · [中文使用说明](../README.zh-CN.md) · [Device benchmarks](../Benchmarks/README.md)

Run these commands from the repository root on macOS. SwiftPM consumers use the checked-in resources directly. The tools here run only when you explicitly regenerate, compare or test those resources.

## Choose a check

| Goal | Command | Requirements and outputs |
| --- | --- | --- |
| Run the local unit tests | `swift test -c release` | Swift 5.9+. Two fixture tests skip without `NATIVE_FIXTURES`. |
| Rebuild grammars and run all macOS tests | `Tools/check.sh` | Node.js 20+, npm, curl, tar, shasum, Swift. Updates the working tree and local fixtures. |
| Test a reviewed version in isolation | `Tools/check.sh 11.12.0` | Same dependencies. Uses a temporary package and removes it after testing. |
| Generate a separate Swift package | `Tools/check.sh 11.13.0 grouped .build/examples/grouped` | Also requires Python 3.10+. Select a fresh output path. |
| Regenerate the built-in themes | `node Tools/themes.cjs "$LEGACY"` | Node.js and a HighlighterSwift 3.1.0 checkout. Updates the palette source and notices. |
| Compare UIKit styles with the original wrapper | `bash Benchmarks/Themes/check.sh` | Xcode, XcodeGen, an iOS Simulator and the exported `LEGACY` and `SIM` variables below. |

Files ending in `.cjs` are JavaScript modules that use Node's CommonJS loader. They run directly with `node`. No TypeScript compiler or JavaScript runtime is linked into the library. Python handles the Swift code generation experiments, benchmark analysis and HTML reports. Bash coordinates the builds.

## Grammar generation

```sh
Tools/check.sh
git diff --stat -- Sources/SyntaxHighlightKit/Grammars
NATIVE_FIXTURES="$PWD/Tools/fixtures.json" swift test -c release
```

The first command installs locked npm dependencies with lifecycle scripts disabled. It downloads the source archive for the version in [package.json](package.json), checks its SHA-256 against [Baselines.json](../Tests/SyntaxHighlightKitTests/Baselines.json), runs the optimizer checks and regenerates the grammar resources. To reuse an archive, set `HLJS_ARCHIVE` to the absolute path of the matching GitHub tag tarball. npm still needs a populated cache or network access.

The last command reruns the corpus tests without regenerating files. Check the output for `MATCHED` (token scopes and ranges against highlight.js), `AUTODETECT` (language, relevance and UTF-16 token ranges against `highlightAuto`), and `STREAM` (sample count and number of prefixes compared with full scans). If a checksum fails, check the source and version before updating a baseline.

| File | Responsibility |
| --- | --- |
| [export.cjs](export.cjs) | Compile upstream language definitions, translate patterns and callbacks, then write `Grammars/registry.nh` and a raw DEFLATE JSON table per language. |
| [boundaries.cjs](boundaries.cjs), [literals.cjs](literals.cjs), [name-hints.cjs](name-hints.cjs), [resume.cjs](resume.cjs) | Analyze ECMAScript patterns for optimizations and candidate stream restart points. |
| [optimizer.test.cjs](optimizer.test.cjs) | Exercise optimized patterns and fallback cases. |
| [fixtures.cjs](fixtures.cjs) | Run the upstream markup and detection samples in both parsing modes, capture automatic results for the detection suite, and write `Tools/fixtures.json`. The driver also copies that file to `Benchmarks/fixtures.json`. |
| [control.cjs](control.cjs) | Create a benchmark-only HighlighterSwift copy using the matched JS version. See the [device instructions](../Benchmarks/README.md). |

### Evaluate an upstream release

```sh
Tools/check.sh "$VERSION" grouped ".build/candidates/$VERSION" "$SHA256"
```

Supply an exact version, the independently verified lowercase SHA-256 of the tag archive, and an unused output directory. Only run this on a trusted upstream release. The script executes its JavaScript grammar definitions. For an unreviewed version it builds a candidate baseline using [reference.cjs](../Benchmarks/Codegen/reference.cjs) and the [Swift coverage probe](../Benchmarks/Codegen/Coverage.swift). The candidate stays inside the generated package.

Review the callback mapping, regex compatibility, language and token counts, strict-mode cases, and streaming results. To adopt a version, copy the reviewed entry into the repository baseline, update both highlight.js and @highlightjs/cdn-assets in `Tools/package.json`, refresh the lockfile with `npm --prefix Tools install --package-lock-only --ignore-scripts`, then run `Tools/check.sh`. Check for obsolete grammar files, update the version and notices, and compare the generated changes. [Storage variants and reproduction details](../Benchmarks/Codegen/README.md) cover `direct`, `packed`, `table` and `grouped`.

## Themes and UIKit

Grammar and theme sources are versioned separately. The palette generator reads the CSS and license from a local [HighlighterSwift 3.1.0](https://github.com/smittytone/HighlighterSwift/tree/3.1.0) checkout.

```sh
mkdir -p .build
export LEGACY="$PWD/.build/HighlighterSwift"
git clone --depth 1 --branch 3.1.0 https://github.com/smittytone/HighlighterSwift.git "$LEGACY"
node Tools/themes.cjs "$LEGACY"
git diff -- Sources/SyntaxHighlightKit/Palettes.swift THEME_NOTICES.md
xcrun simctl list devices available
```

Use the clone command once, or point `LEGACY` to an existing checkout. Select an available iOS Simulator UDID and set `SIM` in the same shell.

```sh
export SIM="YOUR_SIMULATOR_UDID"
xcodebuild test -scheme SyntaxHighlightKit -configuration Release \
  -destination "platform=iOS Simulator,id=$SIM" ENABLE_TESTABILITY=YES CODE_SIGNING_ALLOWED=NO
bash Benchmarks/Themes/check.sh
```

The second command generates a temporary Xcode project and compares each palette on seven samples. See the [theme comparison](../Benchmarks/Themes/README.md) for accepted differences. Use the macOS corpus run above for fixtures when the simulator has no fixture path.

## Historical reports

```sh
python3 Benchmarks/report.py
python3 Benchmarks/Codegen/report.py
python3 Benchmarks/Streaming/report.py
```

Each command rebuilds its own `Results/index.html` from the included data. Open the file locally to explore the results. These commands do not collect new measurements. See [streaming and size](../Benchmarks/Streaming/README.md) for device setup, [grammar storage](../Benchmarks/Codegen/README.md) for code generation, and [the benchmark guide](../Benchmarks/README.md) for regex replay and full-block tests.
