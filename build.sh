#!/bin/bash
# Tests, then builds build/KeyDeck.app with the keydeck command inside. "./build.sh test" stops after the tests.
# "./build.sh chip" runs only the tests that use this Mac's real security chip. Nothing else here touches it.
set -euo pipefail
cd "$(dirname "$0")"; mkdir -p build
V=(-swift-version 5 -target "$(uname -m)-apple-macosx15.0")
KEYS=(Sources/Core/{EnvText,KeyFile,Vault}.swift)
CORE=("${KEYS[@]}" Sources/Core/{Provider,KeyMeta,KeyImport,KeyTester,LeakScanner,BrandIcons,BrandIconData}.swift)
DECK=("${CORE[@]}" Sources/Core/{Deck,DeckVault,VaultPlace,Prefs}.swift)
together() { local f=0 p; for p in "${JOBS[@]}"; do wait "$p" || f=1; done; JOBS=(); return $f; }     # fails if any of them failed

if [ "${1:-}" = chip ]; then swiftc "${V[@]}" "${KEYS[@]}" Tests/Chip/main.swift -o build/chiptests && exec ./build/chiptests; fi

JOBS=()
swiftc "${V[@]}" "${CORE[@]}" Tests/*.swift -o build/tests & JOBS+=($!)
swiftc "${V[@]}" -D DEV "${DECK[@]}" Tests/Lock/main.swift -o build/locktests & JOBS+=($!)
swiftc "${V[@]}" -O -D VAULT_TESTS -D DEV "${DECK[@]}" CLI/{Filter,Prompt,Surroundings,Watcher,Notice}.swift Tests/Vault/*.swift -o build/vaulttests & JOBS+=($!)
swiftc "${V[@]}" -O "${KEYS[@]}" CLI/{Filter,Prompt,Program,Surroundings,Watcher,Command}.swift Tests/Vault/Pretend.swift Tests/CLI/main.swift -o build/keydeck-test & JOBS+=($!)
together
run() { local n="$1"; shift; if "$@" > "build/$n.log" 2>&1; then tail -1 "build/$n.log"; else grep -v '^ok' "build/$n.log" | tail -40; echo "$n tests failed; see build/$n.log"; return 1; fi; }
run core ./build/tests & JOBS+=($!)
run lock ./build/locktests & JOBS+=($!)
for part in format files deck filter cli; do run "vault-$part" ./build/vaulttests "$part" & JOBS+=($!); done
together
[ "${1:-}" = test ] && exit 0

A=build/KeyDeck.app; rm -rf "$A" build/KeyDeck.iconset; mkdir -p "$A/Contents/MacOS" "$A/Contents/Helpers" "$A/Contents/Resources" build/KeyDeck.iconset
swiftc "${V[@]}" -parse-as-library -O $(find Sources -name '*.swift') -o "$A/Contents/MacOS/KeyDeck" & JOBS+=($!)
swiftc "${V[@]}" -O "${KEYS[@]}" CLI/*.swift -o "$A/Contents/Helpers/keydeck" & JOBS+=($!)
together
# The pretend chip, demo mode and the places where tests stop the program must never ship.
for f in "$A/Contents/MacOS/KeyDeck" "$A/Contents/Helpers/keydeck"; do
  nm "$f" > build/symbols.txt; strings - "$f" >> build/symbols.txt
  if grep -qE 'SoftChip|VaultStep.*reached|KT_PERSON|KEYDECK_DEMO|sk-ant-fake|keydeck\.practice|KeyDeck Practice' build/symbols.txt; then echo "test code found in $f"; exit 1; fi
done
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
<key>CFBundleShortVersionString</key><string>3.1</string>
<key>CFBundleVersion</key><string>5</string>
<key>LSMinimumSystemVersion</key><string>15.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
<key>NSFaceIDUsageDescription</key><string>Unlock to show or copy your keys.</string>
</dict></plist>
P
# The hardened runtime keeps other programs from loading code into these two or reading their memory.
codesign --force --options runtime --identifier local.keydeck.command --sign - "$A/Contents/Helpers/keydeck"
codesign --force --options runtime --sign - "$A"
codesign --verify --strict --deep "$A"
for f in "$A" "$A/Contents/Helpers/keydeck"; do [[ "$(codesign -dv "$f" 2>&1)" == *'runtime)'* ]] || { echo "$f isn't hardened"; exit 1; }; done
echo "built $A"
