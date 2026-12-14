#!/bin/bash
# Збирає універсальний Rimshot.app (Apple Silicon + Intel) поруч із цим скриптом
# і пакує його в Rimshot-<версія>.zip для розповсюдження.
#
#   ./build.sh                      — звичайна збірка. Якщо в зв'язці ключів є
#                                     сертифікат «Rimshot Local Signing», підписує ним:
#                                     тоді дозвіл «Універсального доступу» не злітає
#                                     після перезбирання. Інакше — ad-hoc підпис.
#   VERSION=1.2 ./build.sh          — задати номер версії
#   SIGN_ID="Developer ID Application: Ім'я (TEAMID)" ./build.sh
#                                   — підписати сертифікатом Apple Developer
set -e
cd "$(dirname "$0")"

VERSION="${VERSION:-0.1.0}"
LOCAL_ID="Rimshot Local Signing"
if [ -z "$SIGN_ID" ]; then
  if security find-identity -p codesigning 2>/dev/null | grep -q "\"$LOCAL_ID\""; then
    SIGN_ID="$LOCAL_ID"
  else
    SIGN_ID="-"
  fi
fi
MIN_MACOS="11.0"
APP="Rimshot.app"
BUILD="build"

rm -rf "$APP" "$BUILD"
mkdir -p "$APP/Contents/MacOS" "$BUILD"

for ARCH in arm64 x86_64; do
  echo "Компілюю для $ARCH…"
  swiftc -O -swift-version 5 Sources/*.swift \
    -target "$ARCH-apple-macos$MIN_MACOS" \
    -framework Cocoa \
    -o "$BUILD/Rimshot-$ARCH"
done

lipo -create "$BUILD/Rimshot-arm64" "$BUILD/Rimshot-x86_64" \
  -output "$APP/Contents/MacOS/Rimshot"
rm -rf "$BUILD"

mkdir -p "$APP/Contents/Resources"
cp assets/Rimshot.icns "$APP/Contents/Resources/Rimshot.icns"

cat > "$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Rimshot</string>
  <key>CFBundleIdentifier</key><string>app.rimshot.mac</string>
  <key>CFBundleExecutable</key><string>Rimshot</string>
  <key>CFBundleIconFile</key><string>Rimshot</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>LSMinimumSystemVersion</key><string>$MIN_MACOS</string>
  <key>LSUIElement</key><true/>
</dict>
</plist>
EOF

if [ "$SIGN_ID" = "-" ] || [ "$SIGN_ID" = "$LOCAL_ID" ]; then
  codesign --force --sign "$SIGN_ID" "$APP"
else
  codesign --force --options runtime --timestamp --sign "$SIGN_ID" "$APP"
fi

ZIP="Rimshot-$VERSION.zip"
rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"

echo "Архітектури: $(lipo -archs "$APP/Contents/MacOS/Rimshot")"
echo "Підпис:      $SIGN_ID"
echo "Готово: $(pwd)/$APP"
echo "Архів:  $(pwd)/$ZIP"
