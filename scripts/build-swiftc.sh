#!/bin/bash
# 备用构建：不依赖 SwiftPM，直接用 swiftc 编译（命令行工具损坏时使用）
set -euo pipefail
cd "$(dirname "$0")/.."
SDK=${SDK:-$(xcrun --show-sdk-path)}
ARCH=$(uname -m)
T="$ARCH-apple-macosx13.0"
O=.build/sw; mkdir -p "$O" .build/release
xcrun swiftc -swift-version 5 -sdk "$SDK" -target "$T" -O -parse-as-library -module-name DisplayCore -emit-module -emit-module-path "$O/DisplayCore.swiftmodule" -emit-library -static -o "$O/libDisplayCore.a" Sources/DisplayCore/*.swift
xcrun swiftc -swift-version 5 -sdk "$SDK" -target "$T" -O -parse-as-library -I "$O" -L "$O" -lDisplayCore Sources/BetterScreenApp/*.swift -o .build/release/BetterScreenApp
xcrun swiftc -swift-version 5 -sdk "$SDK" -target "$T" -O -I "$O" -L "$O" -lDisplayCore Sources/betterscreen/main.swift -o .build/release/betterscreen
SKIP_SWIFT_BUILD=1 ./scripts/build.sh
