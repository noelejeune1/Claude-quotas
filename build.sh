#!/bin/bash
# Compile « Claude Quota.app » (binaire universel Apple Silicon + Intel, macOS 13 ou plus).
#
#   ./build.sh               compile, installe dans ~/Applications et lance l'app
#   ./build.sh --build-only  compile seulement, dans ./build/ (utilisé par la CI)
cd "$(dirname "$0")" || exit 1

if ! command -v swiftc >/dev/null; then
  echo "swiftc introuvable : lance 'xcode-select --install' puis relance ce script."; exit 1
fi

BUILD_ONLY=0
[ "${1:-}" = "--build-only" ] && BUILD_ONLY=1

if [ $BUILD_ONLY = 1 ]; then APP="$PWD/build/Claude Quota.app"; else APP="$HOME/Applications/Claude Quota.app"; fi
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

[ $BUILD_ONLY = 0 ] && pkill -x ClaudeQuota 2>/dev/null

for ARCH in arm64 x86_64; do
  echo "→ compilation $ARCH"
  swiftc -O -swift-version 5 -target "$ARCH-apple-macos13.0" Sources/*.swift -o "$TMP/ClaudeQuota-$ARCH" 2>&1 \
    | grep -v "deprecated in macOS 14" | grep -E "error|warning: unre"
  [ -x "$TMP/ClaudeQuota-$ARCH" ] || { echo "ECHEC COMPILATION ($ARCH)"; exit 1; }
done

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
lipo -create "$TMP/ClaudeQuota-arm64" "$TMP/ClaudeQuota-x86_64" -output "$APP/Contents/MacOS/ClaudeQuota"
cp Info.plist "$APP/Contents/Info.plist"
# Commit dont l'app est issue : sert à la mise à jour (comparaison avec la release « latest »)
COMMIT="${CQ_COMMIT:-$(git rev-parse HEAD 2>/dev/null)}"
if [ -n "$COMMIT" ]; then
  /usr/libexec/PlistBuddy -c "Add :CQCommit string $COMMIT" "$APP/Contents/Info.plist"
  DATE="$(git show -s --format=%ct "$COMMIT" 2>/dev/null)"
  [ -n "$DATE" ] && /usr/libexec/PlistBuddy -c "Add :CQCommitDate string $DATE" "$APP/Contents/Info.plist"
fi
cp AppIcon.icns ClaudeLogo.png "$APP/Contents/Resources/"
codesign --force --sign - "$APP" 2>&1 | grep -v "replacing existing signature"

if [ $BUILD_ONLY = 1 ]; then
  echo "OK : $APP"
else
  open "$APP"
  echo "OK : $APP installée et lancée"
fi
