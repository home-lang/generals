#!/usr/bin/env bash
# Install C&C Generals: Zero Hour as a native macOS app (/Applications/Generals.app)
# plus a convenient `generals` CLI launcher in ~/.local/bin/generals.
#
# Uses APFS copy-on-write cloning (cp -c) for audio assets so the bundle is
# standalone while consuming near-zero extra SSD space.
#
# Usage:
#   ./scripts/install-macos.sh [--user] [--link] [--optimize MODE] [--skip-build]
#     --user             Install to ~/Applications/Generals.app instead of /Applications/Generals.app
#     --link             Symlink Resources/audio to repo assets/audio instead of APFS-cloning
#     --optimize MODE    Zig optimize mode (default: ReleaseFast; e.g. Debug, ReleaseSafe)
#     --skip-build       Package existing zig-out/bin/generals without rebuilding

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

INSTALL_BASE="/Applications"
USE_SYMLINK=false
OPT_MODE="ReleaseFast"
SKIP_BUILD=false

while [ $# -gt 0 ]; do
    case "$1" in
        --user) INSTALL_BASE="$HOME/Applications"; shift ;;
        --link) USE_SYMLINK=true; shift ;;
        --skip-build) SKIP_BUILD=true; shift ;;
        --optimize)
            OPT_MODE="${2:?Missing argument for --optimize}"
            shift 2
            ;;
        --optimize=*)
            OPT_MODE="${1#--optimize=}"
            shift
            ;;
        -h|--help)
            echo "Usage: $0 [--user] [--link] [--optimize MODE] [--skip-build]"
            exit 0
            ;;
        *)
            echo "Unknown option: $1" >&2
            exit 1
            ;;
    esac
done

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
    echo "[1/5] Building Generals ($OPT_MODE)..."
    zig build -j1 -Doptimize="$OPT_MODE"
else
    echo "[1/5] Skipping build (--skip-build)..."
fi

BIN_SRC="$PROJECT_DIR/zig-out/bin/generals"
if [ ! -f "$BIN_SRC" ]; then
    echo "ERROR: Build did not produce $BIN_SRC" >&2
    exit 1
fi

echo "[2/5] Creating app bundle at $APP_BUNDLE..."
rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cp "$BIN_SRC" "$MACOS_DIR/Generals"
chmod +x "$MACOS_DIR/Generals"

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
    <string>Generals</string>
    <key>CFBundleDisplayName</key>
    <string>C&amp;C Generals</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleSignature</key>
    <string>GNRL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.5</string>
    <key>CFBundleVersion</key>
    <string>105</string>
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

echo "[3/5] Installing icon & audio assets..."
if [ -f "$PROJECT_DIR/assets/icon/Generals.icns" ]; then
    cp "$PROJECT_DIR/assets/icon/Generals.icns" "$RESOURCES_DIR/Generals.icns"
fi

if [ -d "$PROJECT_DIR/assets/audio" ]; then
    if [ "$USE_SYMLINK" = true ]; then
        ln -s "$PROJECT_DIR/assets/audio" "$RESOURCES_DIR/audio"
    else
        # APFS copy-on-write clone uses zero extra disk blocks while remaining standalone
        if ! cp -cR "$PROJECT_DIR/assets/audio" "$RESOURCES_DIR/audio" 2>/dev/null; then
            ln -s "$PROJECT_DIR/assets/audio" "$RESOURCES_DIR/audio"
        fi
    fi
fi

echo "[4/5] Ad-hoc signing & registering with LaunchServices..."
codesign --force --sign - "$APP_BUNDLE" >/dev/null 2>&1 || true
LSREG="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
if [ -x "$LSREG" ]; then
    "$LSREG" -f "$APP_BUNDLE" >/dev/null 2>&1 || true
fi

echo "[5/5] Installing CLI launcher (~/.local/bin/generals)..."
mkdir -p "$HOME/.local/bin"
cat > "$HOME/.local/bin/generals" << LAUNCHER
#!/usr/bin/env bash
if [ "\${1:-}" = "--fg" ]; then
    exec "$MACOS_DIR/Generals"
else
    exec open -a "$APP_BUNDLE"
fi
LAUNCHER
chmod +x "$HOME/.local/bin/generals"

echo ""
echo "Installed successfully!"
echo "  App: $APP_BUNDLE"
echo "  CLI: $HOME/.local/bin/generals"
echo "Launch via Spotlight ('Generals'), Finder (/Applications), or: open -a \"$APP_BUNDLE\""
