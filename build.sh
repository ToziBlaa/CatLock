#!/bin/zsh
# Teste, compile, signe et installe CatLock dans ~/Applications
set -e
cd "$(dirname "$0")"
APP="build/CatLock.app"
rm -rf build && mkdir -p "$APP/Contents/MacOS"
swiftc -swift-version 5 Combo.swift test.swift -o build/test && build/test
swiftc -swift-version 5 -O Combo.swift BuiltIn.swift main.swift -o "$APP/Contents/MacOS/CatLock" \
  -framework Cocoa -framework ServiceManagement -framework IOKit
"$APP/Contents/MacOS/CatLock" --check
cp Info.plist "$APP/Contents/Info.plist"
# Certificat « Apple Development » si disponible, sinon signature locale (ad hoc)
ID="Apple Development"
security find-identity -v -p codesigning | grep -q "$ID" || ID="-"
codesign --force --sign "$ID" "$APP"
pkill -x CatLock 2>/dev/null || true
mkdir -p ~/Applications
rm -rf ~/Applications/CatLock.app
cp -R "$APP" ~/Applications/
echo "Installé : ~/Applications/CatLock.app"
