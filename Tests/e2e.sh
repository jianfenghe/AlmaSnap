#!/bin/bash
# AlmaSnap 端到端实机测试（需要已解锁的桌面会话及屏幕录制/辅助功能权限）
# 用法：./Tests/e2e.sh
# 会：构建 .app → 启动 → 模拟 ⌥⇧A → 拖选 → 画矩形 → ⌘Z 撤销 → 回车复制 → 校验剪贴板 PNG → 校验保存 → 清理
set -uo pipefail
export ALMASNAP_SKIP_MOVE_PROMPT=1
cd "$(dirname "$0")/.."
ROOT="$(pwd)"
TMP="$ROOT/.build/e2e-tmp"
mkdir -p "$TMP"
trap 'pkill -x AlmaSnap 2>/dev/null || true' EXIT
PASS=0; FAIL=0
ok()   { echo "  PASS: $1"; PASS=$((PASS+1)); }
bad()  { echo "  FAIL: $1"; FAIL=$((FAIL+1)); }

# --- helpers (compiled once) ---
if [ ! -x "$TMP/ev" ]; then
cat > "$TMP/ev.swift" <<'EOF'
import CoreGraphics
import Foundation
let a = CommandLine.arguments
func key(_ code: CGKeyCode, _ flags: CGEventFlags) {
    let s = CGEventSource(stateID: .hidSystemState)
    let d = CGEvent(keyboardEventSource: s, virtualKey: code, keyDown: true)!; d.flags = flags; d.post(tap: .cghidEventTap); usleep(60_000)
    let u = CGEvent(keyboardEventSource: s, virtualKey: code, keyDown: false)!; u.flags = flags; u.post(tap: .cghidEventTap); usleep(60_000)
}
func mouse(_ t: CGEventType, _ p: CGPoint) {
    CGEvent(mouseEventSource: CGEventSource(stateID: .hidSystemState), mouseType: t, mouseCursorPosition: p, mouseButton: .left)!.post(tap: .cghidEventTap); usleep(25_000)
}
func flags(_ s: String) -> CGEventFlags {
    var f: CGEventFlags = []
    for p in s.split(separator: ",") { switch p { case "cmd": f.insert(.maskCommand); case "shift": f.insert(.maskShift); case "ctrl": f.insert(.maskControl); case "alt": f.insert(.maskAlternate); default: break } }
    return f
}
switch a[1] {
case "key": key(CGKeyCode(UInt16(a[2])!), a.count > 3 ? flags(a[3]) : [])
case "drag":
    let p1 = CGPoint(x: Double(a[2])!, y: Double(a[3])!), p2 = CGPoint(x: Double(a[4])!, y: Double(a[5])!)
    mouse(.mouseMoved, p1); usleep(100_000); mouse(.leftMouseDown, p1)
    for i in 1...10 { let t = Double(i)/10; mouse(.leftMouseDragged, CGPoint(x: p1.x+(p2.x-p1.x)*t, y: p1.y+(p2.y-p1.y)*t)) }
    mouse(.leftMouseUp, p2)
case "click":
    let p = CGPoint(x: Double(a[2])!, y: Double(a[3])!)
    mouse(.mouseMoved, p); usleep(100_000); mouse(.leftMouseDown, p); mouse(.leftMouseUp, p)
default: break
}
EOF
swiftc "$TMP/ev.swift" -o "$TMP/ev" 2>/dev/null
cat > "$TMP/pb.swift" <<'EOF'
import AppKit
let pb = NSPasteboard.general
if let d = pb.data(forType: .png), let rep = NSBitmapImageRep(data: d) {
    print("\(rep.pixelsWide) \(rep.pixelsHigh)")
    try? d.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
} else { print("none") }
EOF
swiftc "$TMP/pb.swift" -o "$TMP/pb" 2>/dev/null
cat > "$TMP/wins.swift" <<'EOF'
import CoreGraphics
let l = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
let n = l.filter { ($0[kCGWindowOwnerName as String] as? String ?? "") == "AlmaSnap" }.count
print(n)
EOF
swiftc "$TMP/wins.swift" -o "$TMP/wins" 2>/dev/null
cat > "$TMP/red.swift" <<'EOF'
import AppKit
let rep = NSBitmapImageRep(data: NSImage(contentsOfFile: CommandLine.arguments[1])!.tiffRepresentation!)!
var c = 0
for y in stride(from: 0, to: rep.pixelsHigh, by: 2) { for x in stride(from: 0, to: rep.pixelsWide, by: 2) {
    let p = rep.colorAt(x: x, y: y)!
    if p.redComponent > 0.7 && p.greenComponent < 0.45 && p.blueComponent < 0.45 { c += 1 }
}}
print(c)
EOF
swiftc "$TMP/red.swift" -o "$TMP/red" 2>/dev/null
fi
EV="$TMP/ev"; PB="$TMP/pb"; WINS="$TMP/wins"; RED="$TMP/red"

echo "== 0. locked screen check"
LOCKED=$(ioreg -n Root -d1 | grep -o 'CGSSessionScreenIsLocked"=Yes' | head -1)
if [ -n "$LOCKED" ]; then echo "  SKIP: 屏幕已锁定，无法做 GUI E2E（请解锁后重跑）"; exit 2; fi

echo "== 1. build"
./scripts/build_app.sh > "$TMP/build.log" 2>&1 || { bad "build_app.sh"; tail -5 "$TMP/build.log"; exit 1; }
ok "build_app.sh → dist/AlmaSnap.app"
test -x dist/AlmaSnap.app/Contents/MacOS/AlmaSnap && ok "executable exists"

echo "== 2. launch"
pkill -x AlmaSnap 2>/dev/null; sleep 0.5
nohup ./dist/AlmaSnap.app/Contents/MacOS/AlmaSnap > "$TMP/app.log" 2>&1 &
APP_PID=$!; sleep 1.5
kill -0 $APP_PID 2>/dev/null && ok "process alive (pid $APP_PID)" || bad "process died"

echo "== 3. hotkey ⌥⇧A opens overlay"
$EV key 0 alt,shift; sleep 1.0
N=$($WINS); [ "$N" -ge 1 ] && ok "overlay panel present (windows=$N)" || bad "no overlay window"
pkill -x AlmaSnap 2>/dev/null; sleep 0.5

echo "== 4. select → annotate → undo → copy"
nohup ./dist/AlmaSnap.app/Contents/MacOS/AlmaSnap > "$TMP/app.log" 2>&1 & sleep 1.5
printf '' | pbcopy
$EV key 0 alt,shift; sleep 1.0
$EV drag 300 250 800 550; sleep 0.5
$EV key 15; sleep 0.2          # 'r' rect tool
$EV drag 350 300 550 420; sleep 0.3   # rect #1
$EV drag 600 320 700 450; sleep 0.3   # rect #2
screencapture -x "$TMP/two_rects.png"
$EV key 6 cmd; sleep 0.4       # ⌘Z undo
screencapture -x "$TMP/after_undo.png"
$EV key 36; sleep 0.8          # Enter → copy
SIZE=$($PB "$TMP/copied.png")
[ "$SIZE" = "1000 600" ] && ok "clipboard PNG 1000x600 (expected 2x of 500x300)" || bad "clipboard PNG size: $SIZE (expected 1000 600)"
R1=$($RED "$TMP/two_rects.png"); R2=$($RED "$TMP/after_undo.png")
[ "$R2" -lt "$R1" ] && ok "undo removed a rect on screen ($R1 → $R2 red px)" || bad "undo did not reduce red pixels ($R1 → $R2)"
RED_CLIP=$($RED "$TMP/copied.png")
[ "$RED_CLIP" -gt 0 ] && ok "copied PNG contains red annotation pixels ($RED_CLIP)" || bad "copied PNG has no red annotation"
[ "$($WINS)" = "0" ] && ok "overlay closed after copy" || bad "overlay still present after copy"
pkill -x AlmaSnap 2>/dev/null; sleep 0.5

echo "== 5. save ⌘S (native Save panel)"
SAVE_DIR=$(defaults read com.almasnap.app AlmaSnap.lastSaveDirectory 2>/dev/null || echo "$HOME/Desktop")
[ -d "$SAVE_DIR" ] || SAVE_DIR="$HOME/Desktop"
BEFORE_COUNT=$(ls "$SAVE_DIR"/AlmaSnap_*.png 2>/dev/null | wc -l | tr -d ' ')
BEFORE_LATEST=$(ls -t "$SAVE_DIR"/AlmaSnap_*.png 2>/dev/null | head -1)
nohup ./dist/AlmaSnap.app/Contents/MacOS/AlmaSnap > "$TMP/app.log" 2>&1 & sleep 1.5
$EV key 0 alt,shift; sleep 1.0
$EV drag 200 200 500 400; sleep 0.5
$EV key 1 cmd; sleep 1.0       # ⌘S → native NSSavePanel
$EV key 36; sleep 1.0          # Return → confirm Save
AFTER_LATEST=$(ls -t "$SAVE_DIR"/AlmaSnap_*.png 2>/dev/null | head -1)
AFTER_COUNT=$(ls "$SAVE_DIR"/AlmaSnap_*.png 2>/dev/null | wc -l | tr -d ' ')
if [ -n "$AFTER_LATEST" ] && { [ "$AFTER_COUNT" -gt "$BEFORE_COUNT" ] || [ "$AFTER_LATEST" != "$BEFORE_LATEST" ]; }; then
    ok "saved via native Save panel: $AFTER_LATEST"
    rm -f "$AFTER_LATEST"
else
    bad "no new file in $SAVE_DIR after confirming Save panel"
fi
[ "$($WINS)" = "0" ] && ok "overlay closed after confirming save" || bad "overlay still present after save"
pkill -x AlmaSnap 2>/dev/null; sleep 0.5

echo "== 6. Esc cancels"
nohup ./dist/AlmaSnap.app/Contents/MacOS/AlmaSnap > "$TMP/app.log" 2>&1 & sleep 1.5
$EV key 0 alt,shift; sleep 1.0
$EV key 53; sleep 0.5
[ "$($WINS)" = "0" ] && ok "Esc closed overlay" || bad "Esc did not close overlay"
pkill -x AlmaSnap 2>/dev/null

echo
echo "RESULT: $PASS passed, $FAIL failed"
[ "$FAIL" = "0" ]
