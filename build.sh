#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
skill_dir="${CODEX_HOME:-$HOME/.codex}/skills/.system/skill-installer/scripts"
for helper in github_utils.py list-skills.py install-skill-from-github.py; do
  if [ ! -f "$skill_dir/$helper" ]; then
    printf 'Codex skill-installer 파일을 찾을 수 없습니다: %s\n' "$skill_dir/$helper" >&2
    exit 1
  fi
done
swift build -c release
build_dir=$(mktemp -d)
trap 'rm -rf "$build_dir"' EXIT
app="$build_dir/Quickdex.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources/SkillTools"
cp .build/release/Quickdex "$app/Contents/MacOS/Quickdex"
cp catalog.py workspace.py "$app/Contents/Resources/"
for helper in github_utils.py list-skills.py install-skill-from-github.py; do cp "$skill_dir/$helper" "$app/Contents/Resources/SkillTools/"; done
cp .build/checkouts/SwiftTerm/LICENSE "$app/Contents/Resources/SwiftTerm-LICENSE"
icon_dir="$build_dir/icons"
mkdir -p "$icon_dir"
for size in 16 32 64 128 256 512 1024; do sips -z "$size" "$size" Resources/icon.png --out "$icon_dir/$size.png" >/dev/null; done
/usr/bin/python3 - "$icon_dir" "$app/Contents/Resources/Quickdex.icns" <<'PY'
from pathlib import Path
import struct, sys
root, output = Path(sys.argv[1]), Path(sys.argv[2])
parts = []
for tag, size in [('icp4',16),('icp5',32),('icp6',64),('ic07',128),('ic08',256),('ic09',512),('ic10',1024)]:
    data = (root / f'{size}.png').read_bytes()
    parts.append(tag.encode() + struct.pack('>I', len(data) + 8) + data)
body = b''.join(parts)
output.write_bytes(b'icns' + struct.pack('>I', len(body) + 8) + body)
PY
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Quickdex</string><key>CFBundleDisplayName</key><string>Quickdex</string>
<key>CFBundleIdentifier</key><string>local.edward.quickdex.terminal</string>
<key>CFBundleExecutable</key><string>Quickdex</string><key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>2</string><key>CFBundleShortVersionString</key><string>2.0</string>
<key>CFBundleIconFile</key><string>Quickdex.icns</string><key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
xattr -cr "$app"
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
mkdir -p dist
rm -rf dist/Quickdex.app
ditto --noextattr "$app" dist/Quickdex.app
xattr -d com.apple.FinderInfo dist/Quickdex.app 2>/dev/null || true
codesign --verify --deep --strict dist/Quickdex.app
printf '\n생성 완료: %s\n' 'dist/Quickdex.app' 
