#!/usr/bin/env bash
# Easy one-command Zero Hour .big archive setup helper for macOS
# Supports:
#   1. Already-extracted retail / SteamCMD / EA App / ZHE_BIG100a directory
#   2. A .7z pack (e.g. ~/Downloads/ZHE_BIG100a.7z) with automatic disk-safe extraction
#   3. Downloading official Windows Zero Hour .big files on macOS via SteamCMD (App ID 2732960)
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
CONFIG_DIR="$HOME/Library/Application Support/GeneralsZeroHour"
CONFIG_FILE="$CONFIG_DIR/config.json"

usage() {
  cat <<'EOF'
Usage:
  ./scripts/setup-data.sh <path-to-folder-or-.7z>   Mount or extract a Zero Hour .big folder / .7z pack
  ./scripts/setup-data.sh --steam <steam_username>  Download official Zero Hour .big files via SteamCMD (App 2732960)
  ./scripts/setup-data.sh --detect                  Auto-detect existing Zero Hour .big directories

Default auto-detected locations (no setup needed if .big files are already here):
  1. $GENERALS_DATA_DIR
  2. ~/Library/Application Support/GeneralsZeroHour/Data
  3. ~/Library/Application Support/Steam/steamapps/common/Command & Conquer Generals - Zero Hour
  4. ~/Downloads/ZHE_BIG100a
  5. ~/Games/GeneralsZH
EOF
}

save_config() {
  local dir="$1"
  mkdir -p "$CONFIG_DIR"
  cat > "$CONFIG_FILE" <<EOF
{
  "data_dir": "$dir",
  "no_fps_limit": true,
  "quickstart": false,
  "retail_104": false
}
EOF
  echo "[OK] Saved data_dir to: $CONFIG_FILE"
  echo "     data_dir = $dir"
}

if [[ $# -eq 0 ]]; then
  usage
  exit 0
fi

case "$1" in
  -h|--help)
    usage
    exit 0
    ;;
  --steam)
    if [[ $# -lt 2 ]]; then
      echo "ERROR: Pass your Steam username: ./scripts/setup-data.sh --steam YOUR_USERNAME"
      exit 1
    fi
    STEAM_USER="$2"
    if ! command -v steamcmd >/dev/null 2>&1; then
      echo "Installing steamcmd via Homebrew..."
      brew install steamcmd
    fi
    xattr -dr com.apple.quarantine /opt/homebrew/Caskroom/steamcmd/*/MacOS 2>/dev/null || true
    echo "Downloading official Command & Conquer: Generals - Zero Hour Windows depot (App ID 2732960)..."
    steamcmd +@sSteamCmdForcePlatformType windows +login "$STEAM_USER" +app_update 2732960 validate +quit
    STEAM_DIR="$HOME/Library/Application Support/Steam/steamapps/common/Command & Conquer Generals - Zero Hour"
    if [[ -d "$STEAM_DIR" ]]; then
      save_config "$STEAM_DIR"
    fi
    exit 0
    ;;
  --detect)
    for cand in \
      "${GENERALS_DATA_DIR:-}" \
      "$HOME/Library/Application Support/GeneralsZeroHour/Data" \
      "$HOME/Library/Application Support/Steam/steamapps/common/Command & Conquer Generals - Zero Hour" \
      "$HOME/Downloads/ZHE_BIG100a" \
      "$HOME/Games/GeneralsZH"; do
      [[ -n "$cand" && -d "$cand" ]] || continue
      count="$(find "$cand" -maxdepth 1 -iname '*.big' 2>/dev/null | wc -l | tr -d ' ')"
      if [[ "$count" -gt 0 ]]; then
        echo "[FOUND] $cand ($count .big archives)"
        save_config "$cand"
        exit 0
      fi
    done
    echo "No .big archives found in default locations. Run ./scripts/setup-data.sh --help"
    exit 1
    ;;
esac

SRC="$1"
if [[ -f "$SRC" && "$SRC" == *.7z ]]; then
  OUT_DIR="${2:-${SRC%.7z}}"
  mkdir -p "$OUT_DIR"
  chmod 755 "$OUT_DIR"
  AVAIL_MB="$(df -m "$OUT_DIR" | awk 'NR==2 {print $4}')"
  echo "Extracting .big archives from $SRC -> $OUT_DIR (available disk: ${AVAIL_MB} MB)..."
  if [[ "$AVAIL_MB" -ge 3000 ]]; then
    7z e -y -o"$OUT_DIR" "$SRC" '*.big'
  else
    echo "Low disk space (${AVAIL_MB} MB free): extracting core INI/Maps/Terrain/W3D/Textures/Windows .big archives..."
    7z e -y -o"$OUT_DIR" "$SRC" \
      '*INI*.big' '*Language*.big' '*Maps*.big' '*Terrain*.big' \
      '*Windows*.big' '*WTR*.big' '*IUI*.big' '*VM*.big' 'Scripts*.big' \
      '*W3D*.big' '*Textures*.big'
  fi
  save_config "$OUT_DIR"
elif [[ -d "$SRC" ]]; then
  ABS_DIR="$(cd "$SRC" && pwd)"
  chmod 755 "$ABS_DIR" 2>/dev/null || true
  BIG_COUNT="$(find "$ABS_DIR" -maxdepth 1 -iname '*.big' 2>/dev/null | wc -l | tr -d ' ')"
  if [[ "$BIG_COUNT" -eq 0 ]]; then
    echo "ERROR: No .big archives found in $ABS_DIR"
    exit 1
  fi
  echo "[OK] Found $BIG_COUNT .big archives in $ABS_DIR"
  save_config "$ABS_DIR"
else
  echo "ERROR: Path not found: $SRC"
  exit 1
fi
