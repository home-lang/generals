#!/usr/bin/env bash
# Install native macOS Metal 3D C&C Generals: Zero Hour port to /Applications/Generals.app
# plus CLI launchers ~/.local/bin/generals and ~/.local/bin/sage-cli.
#
# Usage:
#   ./scripts/install-macos.sh [--user] [--optimize MODE] [--skip-build]
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

INSTALL_BASE="/Applications"
OPT_MODE="ReleaseFast"
SKIP_BUILD=false

while [ $# -gt 0 ]; do
    case "$1" in
        --user) INSTALL_BASE="$HOME/Applications"; shift ;;
        --skip-build) SKIP_BUILD=true; shift ;;
        --optimize) OPT_MODE="${2:?Missing argument for --optimize}"; shift 2 ;;
        --optimize=*) OPT_MODE="${1#--optimize=}"; shift ;;
        -h|--help)
            echo "Usage: $0 [--user] [--optimize MODE] [--skip-build]"
            exit 0
            ;;
        *) echo "Unknown option: $1" >&2; exit 1 ;;
    esac
done

# Prefer Zig 0.17.1+ (required by ~/Code/Libraries/zig-*)
ZIG_BIN="zig"
if [ -x "$HOME/.local/share/pantry/global/packages/ziglang.org/v0.17.1/bin/zig" ]; then
    ZIG_BIN="$HOME/.local/share/pantry/global/packages/ziglang.org/v0.17.1/bin/zig"
fi

if [ ! -w "$INSTALL_BASE" ]; then
    INSTALL_BASE="$HOME/Applications"
fi
mkdir -p "$INSTALL_BASE"

APP_BUNDLE="$INSTALL_BASE/Generals.app"
CONTENTS="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS/MacOS"
RESOURCES_DIR="$CONTENTS/Resources"

cd "$PROJECT_DIR"
if [ "$SKIP_BUILD" = false ]; then
    echo "[1/4] Building Generals Zero Hour Metal 3D ($OPT_MODE) with $($ZIG_BIN version)..."
    "$ZIG_BIN" build -j1 -Doptimize="$OPT_MODE"
else
    echo "[1/4] Skipping build (--skip-build)..."
fi

BIN_SRC="$PROJECT_DIR/zig-out/bin/generals"
CLI_SRC="$PROJECT_DIR/zig-out/bin/sage-cli"
if [ ! -f "$BIN_SRC" ]; then
    echo "ERROR: Build did not produce $BIN_SRC" >&2
    exit 1
fi

echo "[2/4] Packaging $APP_BUNDLE..."
rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"
cp "$BIN_SRC" "$MACOS_DIR/Generals"
chmod +x "$MACOS_DIR/Generals"
if [ -f "$CLI_SRC" ]; then
    cp "$CLI_SRC" "$MACOS_DIR/sage-cli"
    chmod +x "$MACOS_DIR/sage-cli"
fi

if [ -f "$PROJECT_DIR/assets/icon/Generals.icns" ]; then
    cp "$PROJECT_DIR/assets/icon/Generals.icns" "$RESOURCES_DIR/Generals.icns"
elif [ -f "$PROJECT_DIR/packaging/Generals.icns" ]; then
    cp "$PROJECT_DIR/packaging/Generals.icns" "$RESOURCES_DIR/Generals.icns"
fi

cat > "$CONTENTS/Info.plist" << 'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>Generals</string>
    <key>CFBundleIdentifier</key>
    <string>com.home-lang.generals</string>
    <key>CFBundleName</key>
    <string>Generals Zero Hour</string>
    <key>CFBundleDisplayName</key>
    <string>C&amp;C Generals: Zero Hour</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleSignature</key>
    <string>GNRL</string>
    <key>CFBundleShortVersionString</key>
    <string>0.2.0</string>
    <key>CFBundleVersion</key>
    <string>200</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleIconFile</key>
    <string>Generals.icns</string>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>LSMinimumSystemVersion</key>
    <string>12.0</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.strategy-games</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSSupportsAutomaticGraphicsSwitching</key>
    <true/>
</dict>
</plist>
PLIST

printf 'APPLGNRL' > "$CONTENTS/PkgInfo"

echo "[3/4] Ad-hoc signing & linking CLI launchers..."
codesign --force --deep --sign - "$APP_BUNDLE" >/dev/null 2>&1 || true

mkdir -p "$HOME/.local/bin"
ln -sf "$MACOS_DIR/Generals" "$HOME/.local/bin/generals"
if [ -f "$MACOS_DIR/sage-cli" ]; then
    ln -sf "$MACOS_DIR/sage-cli" "$HOME/.local/bin/sage-cli"
fi

echo "[4/4] Installed!"
echo "  App Bundle: $APP_BUNDLE"
echo "  CLI:        $HOME/.local/bin/generals  |  $HOME/.local/bin/sage-cli"
echo "  Data setup: ./scripts/setup-data.sh --detect"
