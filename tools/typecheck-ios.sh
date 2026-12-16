#!/bin/bash
# Type-check both Swift targets before building the Rust core; no linking needed.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
SDK=$(xcrun --sdk iphoneos --show-sdk-path)
app_sources=()
while IFS= read -r -d '' source; do app_sources+=("$source"); done < <(find "$ROOT/ConcordiOS" -name '*.swift' -print0)
xcrun swiftc -typecheck -parse-as-library -swift-version 5 \
    -target arm64-apple-ios17.0 -sdk "$SDK" -module-name ConcordiOS \
    -import-objc-header "$ROOT/ConcordiOS/ConcordFFI.h" "${app_sources[@]}"
extension_sources=(
    "$ROOT/ConcordiOS/Models/UsageJournal.swift"
    "$ROOT/ConcordiOS/Models/GeoSeed.swift"
    "$ROOT/ConcordiOS/Models/MinimalConfig.swift"
    "$ROOT/ConcordiOS/Models/ConfigStore.swift"
)
while IFS= read -r -d '' source; do extension_sources+=("$source"); done < <(find "$ROOT/PacketTunnel" -name '*.swift' -print0)
xcrun swiftc -typecheck -parse-as-library -swift-version 5 -application-extension \
    -target arm64-apple-ios17.0 -sdk "$SDK" -module-name PacketTunnel \
    -import-objc-header "$ROOT/PacketTunnel/ConcordFFI.h" "${extension_sources[@]}"
