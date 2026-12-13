#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

LOG_DIR="$ROOT_DIR/build_logs"
mkdir -p "$LOG_DIR"

SUMMARY_SPM_RESOLVE="NOT RUN"
SUMMARY_PLIST_LINT="NOT RUN"
SUMMARY_SPM_TEST="NOT RUN"
SUMMARY_XCODEGEN="NOT RUN"
SUMMARY_WIDGET_BUILD="NOT RUN"
SUMMARY_APP_BUILD="NOT RUN"

print_summary() {
  echo ""
  echo "================ VALIDATION SUMMARY ================"
  echo "DEPENDENCY RESOLUTION : $SUMMARY_SPM_RESOLVE"
  echo "PLIST / PRIVACY LINT  : $SUMMARY_PLIST_LINT"
  echo "SWIFT PACKAGE TESTS   : $SUMMARY_SPM_TEST"
  echo "XCODEGEN GENERATION   : $SUMMARY_XCODEGEN"
  echo "WIDGET EXTENSION BUILD: $SUMMARY_WIDGET_BUILD"
  echo "XCODE APP BUILD       : $SUMMARY_APP_BUILD"
  echo "LOGS DIRECTORY        : $LOG_DIR"
  echo "===================================================="
}
trap print_summary EXIT

echo "=== 1. OS & Toolchain Check ==="
if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "ERROR: This script must be run on macOS (Darwin)." | tee "$LOG_DIR/toolchain.log"
  exit 1
fi

for tool in xcodebuild swift xcrun plutil xcodegen; do
  if ! command -v "$tool" >/dev/null 2>&1; then
    echo "ERROR: Required tool '$tool' not found in PATH." | tee -a "$LOG_DIR/toolchain.log"
    exit 1
  fi
done

{
  sw_vers
  xcodebuild -version
  swift --version
  xcodegen --version
} | tee "$LOG_DIR/toolchain.log"

echo "=== 2. Simulator Destination Discovery ==="
xcrun simctl list devices available > "$LOG_DIR/simulators.log"
if [[ -z "${SIM_DEST:-}" ]]; then
  AUTO_SIM_ID="$(xcrun simctl list devices available -j | /usr/bin/python3 -c '
import json, sys
data = json.load(sys.stdin)
for runtime, devices in sorted(data.get("devices", {}).items(), reverse=True):
    if "iOS" not in runtime:
        continue
    for d in devices:
        if d.get("isAvailable") and "iPhone" in d.get("name", ""):
            print(d["udid"])
            sys.exit(0)
' || true)"
  if [[ -z "$AUTO_SIM_ID" ]]; then
    echo "ERROR: No available iPhone iOS Simulator found. Available devices:" | tee -a "$LOG_DIR/simulators.log"
    cat "$LOG_DIR/simulators.log"
    exit 1
  fi
  SIM_DEST="platform=iOS Simulator,id=$AUTO_SIM_ID"
fi
echo "Using destination: $SIM_DEST" | tee -a "$LOG_DIR/toolchain.log"

echo "=== 3. Plist / Entitlements / Privacy Manifest Lint ==="
if plutil -lint \
  KotatsuApp/Info.plist \
  KotatsuWidgets/Info.plist \
  KotatsuApp/KotatsuApp.entitlements \
  KotatsuWidgets/KotatsuWidgets.entitlements \
  KotatsuApp/PrivacyInfo.xcprivacy \
  KotatsuWidgets/PrivacyInfo.xcprivacy 2>&1 | tee "$LOG_DIR/plist_lint.log"; then
  SUMMARY_PLIST_LINT="PASS"
else
  SUMMARY_PLIST_LINT="FAIL"
  exit 1
fi

echo "=== 4. Resolve Swift Package Dependencies ==="
if swift package resolve 2>&1 | tee "$LOG_DIR/spm_resolve.log"; then
  SUMMARY_SPM_RESOLVE="PASS"
else
  SUMMARY_SPM_RESOLVE="FAIL"
  exit 1
fi

echo "=== 5. Run Swift Package Tests (Without deleting existing Kotatsu.xcodeproj) ==="
if [[ ! -d "Kotatsu.xcodeproj" ]]; then
  if xcodebuild \
    -scheme Kotatsu-Package \
    -destination "$SIM_DEST" \
    test 2>&1 | tee "$LOG_DIR/spm_test.log"; then
    SUMMARY_SPM_TEST="PASS"
  else
    SUMMARY_SPM_TEST="FAIL"
    exit 1
  fi
else
  echo "INFO: Kotatsu.xcodeproj already exists; skipping bare -scheme Kotatsu-Package to preserve Kotatsu.xcodeproj." | tee "$LOG_DIR/spm_test.log"
  SUMMARY_SPM_TEST="SKIPPED (Kotatsu.xcodeproj exists)"
fi

echo "=== 6. Generate Xcode Project ==="
if xcodegen generate 2>&1 | tee "$LOG_DIR/xcodegen.log"; then
  SUMMARY_XCODEGEN="PASS"
else
  SUMMARY_XCODEGEN="FAIL"
  exit 1
fi

echo "=== 7. Inspect Generated Schemes ==="
xcodebuild -project Kotatsu.xcodeproj -list 2>&1 | tee "$LOG_DIR/schemes.log"

echo "=== 8. Build Widget Extension (KotatsuWidgets) ==="
if xcodebuild \
  -project Kotatsu.xcodeproj \
  -target KotatsuWidgets \
  -configuration Debug \
  -destination "$SIM_DEST" \
  CODE_SIGNING_ALLOWED=NO \
  build 2>&1 | tee "$LOG_DIR/xcode_widget_build.log"; then
  SUMMARY_WIDGET_BUILD="PASS"
else
  SUMMARY_WIDGET_BUILD="FAIL"
  exit 1
fi

echo "=== 9. Build Main App & Embedded Widget (KotatsuApp) ==="
if xcodebuild \
  -project Kotatsu.xcodeproj \
  -scheme KotatsuApp \
  -configuration Debug \
  -destination "$SIM_DEST" \
  CODE_SIGNING_ALLOWED=NO \
  build 2>&1 | tee "$LOG_DIR/xcode_app_build.log"; then
  SUMMARY_APP_BUILD="PASS"
else
  SUMMARY_APP_BUILD="FAIL"
  exit 1
fi
