#!/bin/bash
# Fast private build with made-up keys: ./dev.sh <outdir> [shot]
# "shot" launches it in demo mode, captures its window to <outdir>/shot.png and quits it.
set -euo pipefail
cd "$(dirname "$0")"; O="$1"; mkdir -p "$O"
swiftc -swift-version 5 -target "$(uname -m)-apple-macosx15.0" -D DEV -parse-as-library $(find Sources -name '*.swift') -o "$O/KeyDeckDev"
echo "built $O/KeyDeckDev"
[ "${2:-}" = shot ] || exit 0
KEYDECK_DEMO=1 "$O/KeyDeckDev" & P=$!; trap 'kill $P 2>/dev/null || true' EXIT
sleep "${WAIT:-3}"
ID=$(swift - "$P" <<'S'
import CoreGraphics
let pid = Int(CommandLine.arguments[1])!
let l = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as! [[String: Any]]
let mine = l.filter { ($0["kCGWindowOwnerPID"] as? Int) == pid && ($0["kCGWindowLayer"] as? Int) == 0 }
func area(_ w: [String: Any]) -> Double { let b = w["kCGWindowBounds"] as! [String: Double]; return b["Width"]! * b["Height"]! }
if let w = mine.max(by: { area($0) < area($1) }) { print(w["kCGWindowNumber"]!) }
S
)
screencapture -x -o -l "$ID" "$O/shot.png" && echo "$O/shot.png"
