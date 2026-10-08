#!/usr/bin/env bash
# Typechecks the iOS-only sources on Linux against signature stubs of UIKit, Network,
# CoreTelephony, AVFoundation and Darwin. It catches Swift errors in the library code
# (types, optionals, main-actor isolation), not differences from the real iOS SDK:
# build on a Mac for that. Usage (from the repository root):
#   docker run --rm -v "$PWD":/src -w /src swift:6.1-jammy Tools/linux-typecheck/typecheck.sh
set -euo pipefail
cd "$(dirname "$0")/../.."
out="$(mktemp -d)"
for module in UIKit Network CoreTelephony AVFoundation; do
    swiftc -parse-as-library -emit-module -module-name "$module" -emit-module-path "$out/$module.swiftmodule" \
        "Tools/linux-typecheck/stubs/$module.swift"
done
swiftc -typecheck -module-name DeviceInfoKit -swift-version 5 -strict-concurrency=complete -I "$out" \
    Sources/DeviceInfoKit/*.swift Tools/linux-typecheck/DarwinShims.swift
echo "iOS sources typecheck against the stubs."
