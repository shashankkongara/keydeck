#!/bin/bash
# Tests, then builds build/KeyDeck.app
set -euo pipefail
cd "$(dirname "$0")"; mkdir -p build
V=(-swift-version 5 -target "$(uname -m)-apple-macosx14.0")
S=(Sources/KeyFile.swift Sources/Provider.swift Sources/Deck.swift Sources/Views.swift)
swiftc "${V[@]}" Sources/KeyFile.swift Tests/main.swift -o build/tests && ./build/tests | tail -1
swiftc "${V[@]}" -parse-as-library "${S[@]}" Tests/snapshot.swift -o build/snap
A=build/KeyDeck.app; rm -rf "$A" build/KeyDeck.iconset; mkdir -p "$A/Contents/MacOS" "$A/Contents/Resources" build/KeyDeck.iconset
swiftc "${V[@]}" -parse-as-library -O "${S[@]}" Sources/App.swift -o "$A/Contents/MacOS/KeyDeck"
swiftc icon.swift -o build/icon && ./build/icon build/KeyDeck.iconset
iconutil -c icns build/KeyDeck.iconset -o "$A/Contents/Resources/KeyDeck.icns"
cat > "$A/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.keydeck.app</string>
<key>CFBundleName</key><string>KeyDeck</string>
<key>CFBundleExecutable</key><string>KeyDeck</string>
<key>CFBundleIconFile</key><string>KeyDeck</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
<key>NSFaceIDUsageDescription</key><string>Unlock to show or copy your keys.</string>
</dict></plist>
P
codesign --force --sign - "$A" && codesign --verify --strict "$A" && echo "built $A"
