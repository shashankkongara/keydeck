#!/bin/bash
# Builds "KeyDeck Practice.app": real Touch ID and the real security chip, but made-up keys that live in
# ~/KeyDeck Practice, with its own settings and vault. For trying the vault before trusting it.
set -euo pipefail
cd "$(dirname "$0")"; mkdir -p build
O="${1:-build}"; A="$O/KeyDeck Practice.app"; H="$HOME/KeyDeck Practice"
V=(-swift-version 5 -target "$(uname -m)-apple-macosx15.0" -O -D PRACTICE)
rm -rf "$A"; mkdir -p "$A/Contents/MacOS" "$A/Contents/Helpers" "$A/Contents/Resources"
swiftc "${V[@]}" -parse-as-library $(find Sources -name '*.swift') -o "$A/Contents/MacOS/KeyDeckPractice" & P=$!
swiftc "${V[@]}" Sources/Core/{EnvText,KeyFile,Vault}.swift CLI/*.swift -o "$A/Contents/Helpers/keydeck"
wait $P
cat > "$A/Contents/Info.plist" <<'X'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.keydeck.practice</string>
<key>CFBundleName</key><string>KeyDeck Practice</string>
<key>CFBundleExecutable</key><string>KeyDeckPractice</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0</string>
<key>LSMinimumSystemVersion</key><string>15.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSFaceIDUsageDescription</key><string>Unlock the practice keys.</string>
</dict></plist>
X
codesign --force --options runtime --identifier local.keydeck.practice.command --sign - "$A/Contents/Helpers/keydeck"
codesign --force --options runtime --sign - "$A"; codesign --verify --strict --deep "$A"
if [ ! -e "$H" ]; then
  mkdir -p "$H/.secrets"; chmod 700 "$H/.secrets"
  printf "%s\n" "GEMINI_API_KEY='AIzaPracticeOnly00000000000000000000000'" "OPENAI_API_KEY='sk-proj-practice-only-000000000000000000000000'" "WEATHER_API_KEY='practice-weather-12345'" > "$H/.secrets/keys.env"
  chmod 600 "$H/.secrets/keys.env"
fi
echo "built $A"
