#!/bin/bash
set -euo pipefail
# Use an isolated build folder containing only the generated project and test inputs.
root=$(cd "$(dirname "$0")/../.." && pwd)
work=$1
mkdir -p "$work/Inputs" "$work/Sources"
node "$root/Benchmarks/Streaming/prepare.cjs" "$work/Inputs"
cp "$root/Benchmarks/Streaming/Run.swift" "$work/Sources/"
{
  echo 'import UIKit'
  echo 'import Darwin'
  sed -n '/^struct Footprint {/,/^}/p; /^@main/,$p' "$root/Benchmarks/Sources/Benchmark.swift" |
    sed -e '/let engine = ProcessInfo/d' -e 's/if mode == "compat".*/try! runStreaming(mode)/'
} > "$work/Sources/App.swift"
cd "$work"
cat > project.yml <<EOF
name: Streaming
options:
  deploymentTarget:
    iOS: "15.0"
packages:
  SyntaxHighlightKit:
    path: "$PACKAGE"
  HighlighterSwift:
    path: "$JS_PACKAGE"
  TreeSitterHighlighting:
    path: "$TREE"
targets:
  Streaming:
    type: application
    platform: iOS
    sources: [Sources, Inputs]
    dependencies:
      - package: HighlighterSwift
        product: Highlighter
      - package: SyntaxHighlightKit
      - package: TreeSitterHighlighting
    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: "$BID"
        SWIFT_VERSION: "5.0"
        TARGETED_DEVICE_FAMILY: "1"
        GENERATE_INFOPLIST_FILE: YES
        INFOPLIST_KEY_UILaunchScreen_Generation: YES
        INFOPLIST_KEY_UIApplicationSceneManifest_Generation: YES
schemes:
  Streaming:
    build:
      targets:
        Streaming: all
EOF
xcodegen generate
xcodebuild -quiet build -project Streaming.xcodeproj -scheme Streaming -configuration Release \
  -destination 'generic/platform=iOS' -derivedDataPath Build DEVELOPMENT_TEAM="$TEAM" CODE_SIGN_STYLE=Automatic
if [[ ${BUILD_ONLY:-0} != 1 ]]; then
  xcrun devicectl device install app --device "$DEV" Build/Build/Products/Release-iphoneos/Streaming.app
fi
