#!/bin/bash
set -euo pipefail
PROJECT="$(cd "$(dirname "$0")/../.." && pwd)"
OUTPUT="${1:?Specify an output directory}"
mkdir -p "$OUTPUT"
OUTPUT="$(cd "$OUTPUT" && pwd)"
ROOT="$OUTPUT/payload"
SUPPORT="$ROOT/Library/Application Support/RustDeskHeadless"
mkdir -p "$SUPPORT" "$ROOT/Library/LaunchAgents"
SDK=/Library/Developer/CommandLineTools/SDKs/MacOSX.sdk
/Library/Developer/CommandLineTools/usr/bin/clang++ \
  -fobjc-arc -std=c++17 -O2 -Wall -Wextra -Werror \
  -mmacosx-version-min=12.3 -isysroot "$SDK" \
  -framework Foundation -framework CoreGraphics \
  "$PROJECT/src/platform/macos/headless_display.mm" \
  "$PROJECT/src/platform/macos/headless_agent.mm" \
  -o "$SUPPORT/rustdesk-headless-display"
/usr/bin/codesign --force --sign - --timestamp=none "$SUPPORT/rustdesk-headless-display"
/usr/bin/codesign --verify --strict "$SUPPORT/rustdesk-headless-display"
cp "$PROJECT/res/macos-headless/com.rustdesk.headless-display.plist" "$ROOT/Library/LaunchAgents/"
cp "$PROJECT/res/macos-headless/uninstall.sh" "$SUPPORT/"
chmod 755 "$SUPPORT/rustdesk-headless-display" "$SUPPORT/uninstall.sh"
chmod 644 "$ROOT/Library/LaunchAgents/com.rustdesk.headless-display.plist"
/usr/bin/plutil -lint "$ROOT/Library/LaunchAgents/com.rustdesk.headless-display.plist"
mkdir -p "$OUTPUT/scripts"
cp "$PROJECT/res/macos-headless/scripts/postinstall" "$OUTPUT/scripts/postinstall"
chmod 755 "$OUTPUT/scripts/postinstall"
/usr/bin/pkgbuild --root "$ROOT" --ownership recommended \
  --identifier com.rustdesk.headless-display --version 1.1.0.3 \
  --scripts "$OUTPUT/scripts" --install-location / \
  "$OUTPUT/rustdesk-headless-component.pkg"
/usr/bin/productbuild --distribution "$PROJECT/res/macos-headless/Distribution.xml" \
  --package-path "$OUTPUT" "$OUTPUT/rustdesk-headless-display-v1.1-rc3-arm64.pkg"
/usr/sbin/pkgutil --payload-files "$OUTPUT/rustdesk-headless-component.pkg"
/usr/bin/shasum -a 256 "$OUTPUT/rustdesk-headless-display-v1.1-rc3-arm64.pkg"
