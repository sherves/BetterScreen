#!/bin/bash
# 备用提示：由于 BetterScreen 已集成 Swift 6 模块化的 Snug 引擎及 PermissionFlow 依赖，
# 完整构建请直接使用 SwiftPM（scripts/build.sh）。此脚本仅用于只编译 DisplayCore 测试/诊断参考。
set -euo pipefail
cd "$(dirname "$0")/.."
if [ "${ALLOW_CORE_ONLY:-}" != 1 ]; then
    echo "提示：完整 BetterScreen（含 Snug 远控增强引擎）需要 SwiftPM，正在转调 scripts/build.sh..."
    exec bash scripts/build.sh
fi
SDK=${SDK:-$(xcrun --show-sdk-path)}
ARCH=$(uname -m)
T="$ARCH-apple-macosx14.0"
O=.build/sw; mkdir -p "$O"
xcrun swiftc -swift-version 5 -sdk "$SDK" -target "$T" -O -parse-as-library -module-name DisplayCore -emit-module -emit-module-path "$O/DisplayCore.swiftmodule" -emit-library -static -o "$O/libDisplayCore.a" Sources/DisplayCore/*.swift
echo "DisplayCore static library built at $O/libDisplayCore.a"