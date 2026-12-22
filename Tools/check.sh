#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
if [[ $# -gt 1 ]]; then echo "Usage: Tools/check.sh [reference-version]" >&2; exit 2; fi
version=${1:-$(node -p "require('./package.json').dependencies['highlight.js']")}
checksum=$(node -e "const b = require('../Tests/NativeHighlightTests/Baselines.json')[process.argv[1]]; if (!b?.sha256) throw Error('Unknown test baseline'); console.log(b.sha256)" -- "$version")
if [[ $# -eq 1 ]]; then
    # Compare another pinned release in isolation. Its generated language files,
    # npm lockfile, benchmarks and Swift build never touch this working copy.
    root="$tmp/package"
    mkdir -p "$root/Tools" "$root/Sources/NativeHighlight" "$root/Benchmarks"
    cp ../Package.swift "$root/"
    cp -R ../Tests "$root/"
    cp ../Sources/NativeHighlight/*.swift "$root/Sources/NativeHighlight/"
    cp ./*.cjs package.json package-lock.json "$root/Tools/"
    cd "$root/Tools"
    npm install --ignore-scripts --no-audit --no-fund --save-exact --package-lock-only "highlight.js@$version"
fi
npm ci --ignore-scripts --no-audit --no-fund --include=dev
archive="$tmp/highlight.tar.gz"
if [[ -n "${HLJS_ARCHIVE:-}" ]]; then
    cp "$HLJS_ARCHIVE" "$archive"
else
    curl -fsSL --retry 3 "https://codeload.github.com/highlightjs/highlight.js/tar.gz/refs/tags/$version" -o "$archive"
fi
echo "$checksum  $archive" | shasum -a 256 -c -
tar -xzf "$archive" -C "$tmp" "highlight.js-$version/test/markup" "highlight.js-$version/test/detect"
node optimizer.test.cjs
node export.cjs
node fixtures.cjs "$tmp/highlight.js-$version/test"
cp fixtures.json ../Benchmarks/fixtures.json
cd ..
NATIVE_FIXTURES="$PWD/Tools/fixtures.json" swift test -c release
