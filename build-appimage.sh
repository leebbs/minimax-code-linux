#!/usr/bin/env bash
set -euo pipefail

# MiniMax Code Linux AppImage Builder
# Repackages the official MiniMax Code Windows x64 release into a native Linux x86_64 AppImage
# using matching Linux Electron and freshly rebuilt native Node addons (better-sqlite3, node-pty, ripgrep).

REGION="cn"
VERSION=""
INSTALLER=""
FROM_APP_DIR=""
OUT_DIR=""
KEEP_WORK=0

usage() {
  cat << 'EOF'
Usage: ./build-appimage.sh [options]

Options:
  --region <cn|global>     Release channel: cn (大陆版, default) or global (国际版)
  --version <x.y.z>        Specific version to download (default: auto-detect from official latest.yml)
  --installer <file.exe>   Use an already-downloaded official Windows x64 Setup .exe
  --from-app-dir <dir>     Repackage an already-assembled Linux app directory directly into AppImage
  --out <dir>              Output directory (default: ./dist)
  --keep-work              Keep temporary build directory after packaging
  -h, --help               Show this help message

Examples:
  ./build-appimage.sh --region cn
  ./build-appimage.sh --region global
  ./build-appimage.sh --region cn --version 3.1.25
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --region) REGION="$2"; shift 2 ;;
    --version) VERSION="$2"; shift 2 ;;
    --installer) INSTALLER="$2"; shift 2 ;;
    --from-app-dir) FROM_APP_DIR="$2"; shift 2 ;;
    --out) OUT_DIR="$2"; shift 2 ;;
    --keep-work) KEEP_WORK=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage; exit 1 ;;
  esac
done

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OUT_DIR="${OUT_DIR:-$SCRIPT_DIR/dist}"
TOOLS_DIR="$SCRIPT_DIR/tools"
WORK_DIR="$SCRIPT_DIR/work/build-${REGION}-$$"

mkdir -p "$OUT_DIR" "$TOOLS_DIR" "$WORK_DIR"

cleanup() {
  if [[ "$KEEP_WORK" -eq 0 ]]; then
    rm -rf "$WORK_DIR"
  else
    echo "[info] Kept work directory: $WORK_DIR"
  fi
}
trap cleanup EXIT

need_cmd() {
  if ! command -v "$1" >/dev/null 2>&1; then
    echo "[error] Missing required tool: $1" >&2
    exit 1
  fi
}

need_cmd curl
need_cmd python3

if [[ "$REGION" == "cn" ]]; then
  BASE_URL="https://filecdn.minimax.chat/public/minimax-agent-prod/release"
elif [[ "$REGION" == "global" ]]; then
  BASE_URL="https://file.cdn.minimax.io/public/minimax-agent-prod/release"
else
  echo "[error] Invalid --region '$REGION' (expected 'cn' or 'global')" >&2
  exit 1
fi

APP_STAGE="$WORK_DIR/app"

if [[ -n "$FROM_APP_DIR" ]]; then
  echo "[1/4] Using pre-assembled Linux app directory: $FROM_APP_DIR"
  mkdir -p "$APP_STAGE"
  cp -a "$FROM_APP_DIR/." "$APP_STAGE/"
  if [[ -z "$VERSION" ]]; then
    VERSION=$(python3 - "$APP_STAGE/resources/app.asar" << 'PY'
import json, struct, sys
with open(sys.argv[1], "rb") as f:
    _, hlen, _, slen = struct.unpack("<IIII", f.read(16))
    h = json.loads(f.read(slen).decode("utf-8"))
    e = h["files"]["package.json"]
    f.seek(8 + hlen + int(e["offset"]))
    print(json.loads(f.read(e["size"]).decode("utf-8")).get("version", "unknown"))
PY
)
  fi
else
  need_cmd 7z
  need_cmd node
  need_cmd npm

  if [[ -z "$INSTALLER" ]]; then
    if [[ -z "$VERSION" ]]; then
      echo "[1/4] Fetching latest release metadata from $BASE_URL/latest.yml ..."
      LATEST_YML="$(curl -fsSL "$BASE_URL/latest.yml")"
      VERSION="$(printf '%s\n' "$LATEST_YML" | awk '/^version:/ {print $2; exit}')"
      EXE_NAME="$(printf '%s\n' "$LATEST_YML" | awk -F': ' '/^path:/ {print $2; exit}')"
    else
      EXE_NAME="MiniMax Code Setup ${VERSION}-x64.exe"
    fi
    ENCODED_NAME="$(python3 -c 'import urllib.parse,sys; print(urllib.parse.quote(sys.argv[1]))' "$EXE_NAME")"
    DOWNLOAD_URL="${BASE_URL}/${ENCODED_NAME}"
    INSTALLER="$WORK_DIR/MiniMax-Code-Setup-${VERSION}-x64.exe"
    echo "[1/4] Downloading MiniMax Code ${VERSION} (${REGION}) from:"
    echo "      $DOWNLOAD_URL"
    curl -fL --progress-bar -o "$INSTALLER" "$DOWNLOAD_URL"
  else
    echo "[1/4] Using local installer: $INSTALLER"
  fi

  echo "[2/4] Extracting Windows NSIS payload (app-64.7z) ..."
  NSIS_DIR="$WORK_DIR/nsis"
  WIN_APP_DIR="$WORK_DIR/win-app"
  mkdir -p "$NSIS_DIR" "$WIN_APP_DIR"
  7z x -tNsis -y -o"$NSIS_DIR" "$INSTALLER" '$PLUGINSDIR/app-64.7z' >/dev/null
  7z x -y -o"$WIN_APP_DIR" "$NSIS_DIR/\$PLUGINSDIR/app-64.7z" >/dev/null

  # Detect exact Electron & native addon versions
  ELECTRON_VER="$(python3 - "$WIN_APP_DIR/MiniMax Code.exe" << 'PY'
import re, sys
with open(sys.argv[1], "rb") as f:
    data = f.read()
m = re.search(rb'Electron/(\d+\.\d+\.\d+)', data)
print(m.group(1).decode() if m else "42.11.16")
PY
)"
  if [[ -z "$VERSION" ]]; then
    VERSION="$(python3 - "$WIN_APP_DIR/resources/app.asar" << 'PY'
import json, struct, sys
with open(sys.argv[1], "rb") as f:
    _, hlen, _, slen = struct.unpack("<IIII", f.read(16))
    h = json.loads(f.read(slen).decode("utf-8"))
    e = h["files"]["package.json"]
    f.seek(8 + hlen + int(e["offset"]))
    print(json.loads(f.read(e["size"]).decode("utf-8")).get("version", "unknown"))
PY
)"
  fi

  UNP_WIN="$WIN_APP_DIR/resources/app.asar.unpacked/node_modules"
  SQLITE_VER="$(node -p "require('$UNP_WIN/better-sqlite3/package.json').version")"
  PTY_VER="$(node -p "require('$UNP_WIN/node-pty/package.json').version")"
  RG_VER="$(python3 - "$WIN_APP_DIR/resources/app.asar" << 'PY'
import json, struct, sys
with open(sys.argv[1], "rb") as f:
    _, hlen, _, slen = struct.unpack("<IIII", f.read(16))
    h = json.loads(f.read(slen).decode("utf-8"))
    e = h["files"]["node_modules"]["files"]["@vscode"]["files"]["ripgrep"]["files"]["package.json"]
    f.seek(8 + hlen + int(e["offset"]))
    print(json.loads(f.read(e["size"]).decode("utf-8")).get("version", "1.18.0"))
PY
)"

  echo "[2/4] Detected versions: app=${VERSION}, electron=${ELECTRON_VER}, better-sqlite3=${SQLITE_VER}, node-pty=${PTY_VER}, ripgrep=${RG_VER}"

  echo "[3/4] Installing Linux Electron ${ELECTRON_VER} & rebuilding native modules ..."
  NODE_BUILD="$WORK_DIR/node-build"
  mkdir -p "$NODE_BUILD"
  cat > "$NODE_BUILD/package.json" << EOF
{
  "name": "minimax-code-linux-native-build",
  "private": true,
  "dependencies": {
    "better-sqlite3": "${SQLITE_VER}",
    "node-pty": "${PTY_VER}",
    "@vscode/ripgrep": "${RG_VER}"
  },
  "devDependencies": {
    "electron": "${ELECTRON_VER}",
    "@electron/rebuild": "^3.7.2"
  }
}
EOF
  (
    cd "$NODE_BUILD"
    npm install --no-audit --no-fund
    if [[ ! -f "node_modules/electron/dist/electron" ]]; then
      (cd node_modules/electron && node install.js)
    fi
    npx electron-rebuild -v "${ELECTRON_VER}" -f -w better-sqlite3,node-pty
  )

  mkdir -p "$APP_STAGE"
  cp -a "$NODE_BUILD/node_modules/electron/dist/." "$APP_STAGE/"
  mv "$APP_STAGE/electron" "$APP_STAGE/minimax-code"
  rm -f "$APP_STAGE/resources/default_app.asar"
  mkdir -p "$APP_STAGE/resources"

  cp -a "$WIN_APP_DIR/resources/app.asar" "$APP_STAGE/resources/"
  cp -a "$WIN_APP_DIR/resources/app.asar.unpacked" "$APP_STAGE/resources/"
  cp -a "$WIN_APP_DIR/resources/resources" "$APP_STAGE/resources/"
  [[ -f "$WIN_APP_DIR/resources/app-update.yml" ]] && cp -a "$WIN_APP_DIR/resources/app-update.yml" "$APP_STAGE/resources/"

  UNP_STAGE="$APP_STAGE/resources/app.asar.unpacked/node_modules"
  mkdir -p "$UNP_STAGE/better-sqlite3/build/Release"
  cp -f "$NODE_BUILD/node_modules/better-sqlite3/build/Release/better_sqlite3.node" \
        "$UNP_STAGE/better-sqlite3/build/Release/better_sqlite3.node"

  mkdir -p "$UNP_STAGE/node-pty/build/Release" "$UNP_STAGE/node-pty/prebuilds/linux-x64"
  cp -a "$NODE_BUILD/node_modules/node-pty/build/Release/." "$UNP_STAGE/node-pty/build/Release/"
  cp -a "$NODE_BUILD/node_modules/node-pty/build/Release/." "$UNP_STAGE/node-pty/prebuilds/linux-x64/"
  chmod +x "$UNP_STAGE/node-pty/build/Release/spawn-helper" "$UNP_STAGE/node-pty/prebuilds/linux-x64/spawn-helper" 2>/dev/null || true

  if [[ -d "$NODE_BUILD/node_modules/@vscode/ripgrep-linux-x64" ]]; then
    mkdir -p "$APP_STAGE/resources/node_modules/@vscode"
    cp -a "$NODE_BUILD/node_modules/@vscode/ripgrep-linux-x64" "$APP_STAGE/resources/node_modules/@vscode/"
    chmod +x "$APP_STAGE/resources/node_modules/@vscode/ripgrep-linux-x64/bin/rg" 2>/dev/null || true
  fi
fi

echo "[4/4] Assembling AppDir and building AppImage ..."
APPDIR="$WORK_DIR/MiniMaxCode.AppDir"
mkdir -p "$APPDIR/usr/lib/minimax-code"
cp -a "$APP_STAGE/." "$APPDIR/usr/lib/minimax-code/"

# Prepare icon (256x256 PNG)
ICON_SRC_ICO="$APPDIR/usr/lib/minimax-code/resources/resources/icon.ico"
ICON_SRC_TRAY="$APPDIR/usr/lib/minimax-code/resources/resources/tray.png"
if [[ -f "$ICON_SRC_ICO" ]] && command -v ffmpeg >/dev/null 2>&1; then
  ffmpeg -y -i "$ICON_SRC_ICO" -vf "scale=256:256" "$APPDIR/minimax-code.png" >/dev/null 2>&1 || cp "$ICON_SRC_TRAY" "$APPDIR/minimax-code.png"
elif [[ -f "$ICON_SRC_TRAY" ]]; then
  cp "$ICON_SRC_TRAY" "$APPDIR/minimax-code.png"
fi

cat > "$APPDIR/minimax-code.desktop" << 'EOF'
[Desktop Entry]
Name=MiniMax Code
Comment=MiniMax Code Desktop Client (Linux Native Repackage)
Exec=minimax-code %U
Icon=minimax-code
Terminal=false
Type=Application
Categories=Development;IDE;
StartupWMClass=MiniMax Code
EOF

cat > "$APPDIR/AppRun" << 'EOF'
#!/usr/bin/env bash
set -e
HERE="$(dirname "$(readlink -f "${0}")")"
APP_LIB="$HERE/usr/lib/minimax-code"
export NODE_PATH="$APP_LIB/resources/node_modules${NODE_PATH:+:$NODE_PATH}"
export ELECTRON_IS_DEV=0
exec "$APP_LIB/minimax-code" --no-sandbox "$@"
EOF
chmod +x "$APPDIR/AppRun"

# Download appimagetool if needed
APPIMAGETOOL="$TOOLS_DIR/appimagetool-x86_64.AppImage"
if [[ ! -x "$APPIMAGETOOL" ]]; then
  echo "[4/4] Downloading appimagetool-x86_64.AppImage ..."
  curl -fL --progress-bar -o "$APPIMAGETOOL" \
    "https://github.com/AppImage/appimagetool/releases/download/continuous/appimagetool-x86_64.AppImage"
  chmod +x "$APPIMAGETOOL"
fi

OUT_APPIMAGE="$OUT_DIR/MiniMax-Code-${VERSION}-${REGION}-x86_64.AppImage"
ARCH=x86_64 "$APPIMAGETOOL" --appimage-extract-and-run "$APPDIR" "$OUT_APPIMAGE"
chmod +x "$OUT_APPIMAGE"

echo ""
echo "============================================================"
echo "Build succeeded!"
echo "Output: $OUT_APPIMAGE"
ls -lh "$OUT_APPIMAGE"
echo "============================================================"
