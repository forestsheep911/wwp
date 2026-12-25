#!/bin/bash
# Package a local, native-architecture test app. Use a standalone Node distribution.
set -euo pipefail
cd "$(dirname "$0")"
[[ "$(uname -s)" == Darwin ]]
: "${NODE_ROOT:?Set NODE_ROOT to a standalone Node distribution with LICENSE}"
skill="${NOTION_TRANSFER_ROOT:-$HOME/.codex/skills/notion-attachment-transfer}"
out="${WWP_MAC_OUT:-$PWD/../../.local-data/apple/mac-stream}"
mkdir -p "$out"
bundle="$out/Build/Products/Release/WWP.app"
runtime="$NODE_ROOT/bin/node"
"$runtime" -e 'if(Number(process.versions.node.split(".")[0])<24) process.exit(1); require("node:sqlite")'
if otool -L "$runtime" | tail -n +2 | grep -vE '^[[:space:]]+/(usr/lib|System/Library)/'; then
  echo "Node must be standalone" >&2; exit 1
fi
lipo -verify_arch "$(uname -m)" "$runtime"
esbuild=(../../node_modules/.pnpm/esbuild@*/node_modules/esbuild/bin/esbuild)
"${ESBUILD:-${esbuild[0]}}" "$skill/scripts/playback.mjs" --bundle --platform=node --target=node24 --format=esm \
  --define:import.meta.url='"file:///bundled-module"' \
  --banner:js='import {createRequire} from "node:module";const require=createRequire(import.meta.url);' \
  --outfile="$out/playback.mjs"
xcodebuild -scheme WWPMac -configuration Release -destination "platform=macOS,arch=$(uname -m)" \
  -derivedDataPath "$out" ONLY_ACTIVE_ARCH=YES CODE_SIGNING_ALLOWED=NO build >"$out/build.log"
resources="$bundle/Contents/Resources"
mkdir -p "$resources" "$bundle/Contents/Helpers"
cp "$runtime" "$bundle/Contents/Helpers/MediaRuntime"
cp "$NODE_ROOT/LICENSE" "$resources/Node-LICENSE"
cp "$out/playback.mjs" "$resources/"
for dependency in agent-base debug https-proxy-agent yaml ms; do
  license="$skill/node_modules/$dependency/LICENSE"
  [[ -f "$license" ]] || license="$skill/node_modules/$dependency/license.md"
  cp "$license" "$resources/$dependency-LICENSE"
done
codesign --force --sign - "$bundle/Contents/Helpers/MediaRuntime"
codesign --force --sign - "$bundle"
codesign --verify --deep --strict "$bundle"
echo "$bundle"
