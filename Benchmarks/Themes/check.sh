#!/bin/bash
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
: "${LEGACY:?Set LEGACY to the absolute HighlighterSwift 3.1.0 path}"
: "${SIM:?Set SIM to an iOS simulator identifier}"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cp "$root/Benchmarks/Themes/Compare.swift" "$work/"
cd "$work"
cat > project.yml <<EOF
name: ThemeCheck
options:
  deploymentTarget:
    iOS: "15.0"
packages:
  SyntaxHighlightKit:
    path: "$root"
  HighlighterSwift:
    path: "$LEGACY"
targets:
  ThemeCheck:
    type: bundle.unit-test
    platform: iOS
    sources: [Compare.swift]
    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: local.syntax.ThemeCheck
        GENERATE_INFOPLIST_FILE: YES
        SWIFT_VERSION: "5.0"
    dependencies:
      - package: SyntaxHighlightKit
      - package: HighlighterSwift
        product: Highlighter
schemes:
  ThemeCheck:
    build:
      targets:
        ThemeCheck: all
    test:
      targets: [ThemeCheck]
EOF
xcodegen generate
xcodebuild test -scheme ThemeCheck -configuration Release -destination "platform=iOS Simulator,id=$SIM" \
  -derivedDataPath "${THEME_BUILD:-$work/Build}" CODE_SIGNING_ALLOWED=NO
