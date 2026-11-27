#!/bin/bash
# Usage: ./build.sh [install]
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release

APP=".build/app/MacHealth.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/MacHealth "$APP/Contents/MacOS/MacHealth"
cp Info.plist "$APP/Contents/Info.plist"
cp AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
codesign --force --sign - "$APP" >/dev/null 2>&1

echo "Built $APP"

if [ "${1:-}" = "install" ]; then
    INSTALLED="/Applications/Mac Health.app"
    pkill -x MacHealth 2>/dev/null || true
    sleep 1
    rm -rf "$INSTALLED"
    ditto "$APP" "$INSTALLED"
    open "$INSTALLED"
    echo "Installed and launched $INSTALLED"
fi
