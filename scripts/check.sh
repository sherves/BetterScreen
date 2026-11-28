#!/bin/bash
# Fixture checks work with Command Line Tools alone (no XCTest/Xcode installation required).
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/checks
xcrun swiftc -D BETTERSCREEN_FIXTURES -swift-version 5 -parse-as-library -module-name DisplayCore Sources/DisplayCore/*.swift Tests/DisplayCoreTests/*.swift -o .build/checks/display-safety-checks
.build/checks/display-safety-checks
if [ -f SOURCE-SHA256.json ]; then
    python3 -c '
import hashlib, json, sys
manifest = json.load(open("SOURCE-SHA256.json"))
bad = []
for path, expected in manifest.items():
    try:
        actual = hashlib.sha256(open(path, "rb").read()).hexdigest()
    except OSError as e:
        bad.append(f"{path}: {e}")
        continue
    if actual != expected:
        bad.append(f"{path}: expected {expected[:12]} got {actual[:12]}")
if bad:
    print("FAIL: SOURCE-SHA256.json mismatch:\n  " + "\n  ".join(bad), file=sys.stderr)
    sys.exit(1)
print(f"PASS: SOURCE-SHA256.json verified ({len(manifest)} files)")
'
fi
