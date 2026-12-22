#!/bin/bash
set -euo pipefail
if [[ $# -ne 0 && $# -ne 1 && $# -ne 3 && $# -ne 4 ]]; then
    echo "Usage: Tools/check.sh [version [direct|packed|table|grouped new-output-directory [new-version-sha256]]]" >&2
    exit 2
fi
if [[ $# -ge 3 ]]; then
    case "$2" in direct|packed|table|grouped) ;; *) echo "Unknown Swift format" >&2; exit 2 ;; esac
    output=$(python3 -c 'import os,sys; print(os.path.abspath(sys.argv[1]))' "$3")
    if [[ -e "$output" || -L "$output" ]]; then echo "Use a fresh output directory" >&2; exit 2; fi
fi
cd "$(dirname "$0")"
codegen="$PWD/../Benchmarks/Codegen"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
version=${1:-$(node -p "require('./package.json').dependencies['highlight.js']")}
if [[ ! "$version" =~ ^[0-9]+[.][0-9]+[.][0-9]+$ ]]; then echo "Expected an exact version" >&2; exit 2; fi
checksum=$(node -p "require('../Tests/SyntaxHighlightKitTests/Baselines.json')[process.argv[1]]?.sha256 || ''" -- "$version")
candidate=0
if [[ -z "$checksum" ]]; then
    if [[ $# -ne 4 || ! "${4:-}" =~ ^[a-f0-9]{64}$ ]]; then
        echo "A new release needs its verified source SHA-256 and a fresh output directory" >&2
        exit 2
    fi
    checksum="$4"
    candidate=1
elif [[ $# -eq 4 && "$checksum" != "${4:-}" ]]; then
    echo "Checksum conflicts with the reviewed version" >&2
    exit 2
fi
if [[ $# -ge 1 ]]; then
    # Compare another pinned release in isolation. Its generated language files,
    # npm lockfile, benchmarks and Swift build never touch this working copy.
    root="$tmp/package"
    mkdir -p "$root/Tools" "$root/Sources/SyntaxHighlightKit" "$root/Benchmarks"
    cp ../Package.swift "$root/"
    cp -R ../Tests "$root/"
    cp ../Sources/SyntaxHighlightKit/*.swift "$root/Sources/SyntaxHighlightKit/"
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
if [[ "$candidate" == 1 ]]; then
    cp "$codegen/reference.cjs" .
    node reference.cjs "$version" "$checksum"
fi
node export.cjs
node fixtures.cjs "$tmp/highlight.js-$version/test"
if [[ "$candidate" == 1 ]]; then
    swiftc ../Sources/SyntaxHighlightKit/CharacterRule.swift "$codegen/Coverage.swift" -o "$tmp/coverage"
    node reference.cjs "$version" "$checksum" "$tmp/coverage"
    echo "Review the new reference in the generated package before adopting this version."
fi
cp fixtures.json ../Benchmarks/fixtures.json
cd ..
if [[ $# -ge 3 ]]; then
    python3 -B "$codegen/generate.py" --variant "$2" --root "$PWD" --fixtures "$PWD/Tools/fixtures.json" "$output"
else
    NATIVE_FIXTURES="$PWD/Tools/fixtures.json" swift test -c release
fi
