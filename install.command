#!/bin/bash
set -euo pipefail

# Install command for IndexTTS2Demo
# Builds and installs the app to ~/Applications/ as a proper .app bundle.

# Require Xcode Command Line Tools (full Xcode NOT needed).
# Install: xcode-select --install
if ! command -v swift >/dev/null 2>&1; then
  echo "Error: 'swift' not found."
  echo "Install Xcode Command Line Tools:"
  echo "  xcode-select --install"
  exit 1
fi

if ! xcode-select -p >/dev/null 2>&1; then
  echo "Error: No active developer directory found."
  echo "Run: xcode-select --install"
  exit 1
fi

ROOT="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="IndexTTS2Demo"
DERIVED="$ROOT/.build"
BINARY="$DERIVED/release/$APP_NAME"
DEST_DIR="$HOME/Applications"
DEST_APP="$DEST_DIR/$APP_NAME.app"

build_app_bundle() {
  local bundle="$1"
  local binary="$2"
  local macos_dir="$bundle/Contents/MacOS"
  local resources_dir="$bundle/Contents/Resources"

  rm -rf "$bundle"
  mkdir -p "$macos_dir" "$resources_dir"

  cp "$binary" "$macos_dir/$APP_NAME"
  chmod +x "$macos_dir/$APP_NAME"

  cat > "$bundle/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key>
  <string>$APP_NAME</string>
  <key>CFBundleIdentifier</key>
  <string>com.example.$APP_NAME</string>
  <key>CFBundleName</key>
  <string>$APP_NAME</string>
  <key>CFBundleDisplayName</key>
  <string>IndexTTS2 Demo</string>
  <key>CFBundleVersion</key>
  <string>1.0.0</string>
  <key>CFBundleShortVersionString</key>
  <string>1.0.0</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>LSMinimumSystemVersion</key>
  <string>15.0</string>
  <key>NSHighResolutionCapable</key>
  <true/>
  <key>NSMicrophoneUsageDescription</key>
  <string>IndexTTS2Demo uses the microphone for reference audio recording.</string>
</dict>
</plist>
EOF
}

echo "Building $APP_NAME (Release)..."
swift build -c release

# Build MLX Metal shader library (107 MB). Required by MLX for GPU inference.
# Without this, the app crashes at first GPU operation with:
#   "Failed to load the default metallib"
echo "Building MLX Metal shader library..."
METALLIB_SCRIPT="$ROOT/.build/checkouts/speech-swift/scripts/build_mlx_metallib.sh"
if [ -f "$METALLIB_SCRIPT" ]; then
    BUILD_DIR="$ROOT/.build" bash "$METALLIB_SCRIPT" release
else
    echo "  WARNING: metallib build script not found — falling back to manual build"
    MLX_SWIFT_DIR="$DERIVED/checkouts/mlx-swift"
    KERNELS_DIR="$MLX_SWIFT_DIR/Source/Cmlx/mlx/mlx/backend/metal/kernels"
    TMP=$(mktemp -d)
    AIR_FILES=()
    while IFS= read -r src; do
        key=$(printf '%s' "${src#$KERNELS_DIR/}" | shasum -a 256 | awk '{print $1}' | cut -c1-16)
        out="$TMP/$key.air"
        xcrun -sdk macosx metal -x metal -c "$src" -I"$KERNELS_DIR" -I"$MLX_SWIFT_DIR/Source/Cmlx/mlx" -o "$out" 2>/dev/null && AIR_FILES+=("$out")
    done < <(find "$KERNELS_DIR" -name '*.metal' ! -name '*_nax.metal' 2>/dev/null | sort)
    xcrun -sdk macosx metallib "${AIR_FILES[@]}" -o "$DERIVED/release/mlx.metallib" 2>/dev/null
    rm -rf "$TMP"
fi
echo "  mlx.metallib: $(ls -lh "$DERIVED/release/mlx.metallib" 2>/dev/null | awk '{print $5}')"

if [ ! -f "$BINARY" ]; then
  echo "Error: Build succeeded but binary not found at: $BINARY"
  exit 1
fi

echo "Creating app bundle..."
mkdir -p "$DEST_DIR"
rm -rf "$DEST_APP"
build_app_bundle "$DEST_APP" "$BINARY"

# Copy mlx.metallib into the app bundle so it can find it at runtime
if [ -f "$DERIVED/release/mlx.metallib" ]; then
    cp "$DERIVED/release/mlx.metallib" "$DEST_APP/Contents/MacOS/mlx.metallib"
    echo "  Copied mlx.metallib into app bundle"
fi

echo "Installed to ${DEST_APP}"
echo "Done."
open "$DEST_APP"
