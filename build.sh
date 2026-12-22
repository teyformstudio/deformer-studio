#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_DIR="$ROOT_DIR/DeFormer Studio.app"
VENV_DIR="$ROOT_DIR/.venv"
DEFORMER_REPO="$ROOT_DIR/DeFormer-repo"

echo "==> [1/5] Preparing Python environment (.venv)..."
if [ ! -d "$VENV_DIR" ]; then
  python3 -m venv "$VENV_DIR"
fi
"$VENV_DIR/bin/pip" install --upgrade pip >/dev/null
"$VENV_DIR/bin/pip" install "torch>=2.6" "torchaudio>=2.6" soundfile numpy huggingface-hub

echo "==> [2/5] Fetching Meta Research DeFormer..."
if [ ! -d "$DEFORMER_REPO" ]; then
  git clone --depth 1 https://github.com/facebookresearch/DeFormer.git "$DEFORMER_REPO"
fi

echo "==> [3/5] Building AppIcon.icns..."
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources/backend"
ICONSET_DIR="$(mktemp -d)/AppIcon.iconset"
mkdir -p "$ICONSET_DIR"
for s in 16 32 128 256 512; do
  sips -z "$s" "$s" "$ROOT_DIR/assets/AppIcon.png" --out "$ICONSET_DIR/icon_${s}x${s}.png" >/dev/null
  s2=$((s * 2))
  sips -z "$s2" "$s2" "$ROOT_DIR/assets/AppIcon.png" --out "$ICONSET_DIR/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET_DIR" -o "$APP_DIR/Contents/Resources/AppIcon.icns"
rm -rf "$(dirname "$ICONSET_DIR")"

echo "==> [4/5] Copying resources and Info.plist..."
cp "$ROOT_DIR/assets/LogoMark.png" "$APP_DIR/Contents/Resources/LogoMark.png"
cp "$ROOT_DIR/backend/separate_worker.py" "$APP_DIR/Contents/Resources/backend/separate_worker.py"
rm -rf "$APP_DIR/Contents/Resources/backend/deformer"
cp -R "$DEFORMER_REPO/deformer" "$APP_DIR/Contents/Resources/backend/deformer"

cat << 'EOF' > "$APP_DIR/Contents/Info.plist"
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>DeFormerStudio</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>studio.teyform.deformer</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>DeFormer Studio</string>
    <key>CFBundleDisplayName</key>
    <string>DeFormer Studio</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.1</string>
    <key>CFBundleVersion</key>
    <string>2</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSHumanReadableCopyright</key>
    <string>© 2027 Teyform Studio · teyform.studio</string>
</dict>
</plist>
EOF

echo "==> [5/5] Compiling native macOS SwiftUI binary..."
swiftc -parse-as-library \
  "$ROOT_DIR/macos-app/DeFormerStudioApp.swift" \
  -framework SwiftUI -framework AVFoundation -framework UniformTypeIdentifiers -framework AppKit \
  -o "$APP_DIR/Contents/MacOS/DeFormerStudio"

touch "$APP_DIR"
echo "Done! Launch with: open \"$APP_DIR\""
