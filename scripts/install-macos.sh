#!/bin/bash
# Build LDtk and install it as a macOS app, for this Mac's architecture only.
# Destination: $INSTALL_DIR if set, else /Applications if writable, else ~/Applications.
set -euo pipefail

cd "$(dirname "$0")/.."

if [ -z "${INSTALL_DIR:-}" ]; then
	if [ -w /Applications ]; then INSTALL_DIR=/Applications; else INSTALL_DIR="$HOME/Applications"; fi
fi
DEST="$INSTALL_DIR/LDtk.app"

case "$(uname -m)" in
	arm64) ARCH=arm64; OUT=app/redist/mac-arm64/LDtk.app ;;
	*)     ARCH=x64;   OUT=app/redist/mac/LDtk.app ;;
esac

if ! haxelib path deepnightLibs heaps electron >/dev/null 2>&1; then
	echo "Haxe libraries are missing. Run: haxe setup.hxml" >&2
	exit 1
fi

echo "==> Installing Node packages"
(cd app && npm install --no-audit --no-fund)

echo "==> Compiling"
haxe main.hxml
haxe renderer.hxml
haxe cli.hxml

echo "==> Packaging ($ARCH)"
(cd app && CSC_IDENTITY_AUTO_DISCOVERY=false npx --no-install electron-builder build --mac dir "--$ARCH" --publish never)

# Local ad-hoc signature: Apple Silicon refuses to run unsigned apps
codesign --force --deep --sign - "$OUT"
codesign --verify --deep --strict "$OUT"

if pgrep -f "$DEST/Contents/MacOS/" >/dev/null; then
	echo "LDtk is running. Quit it, then run this again." >&2
	exit 1
fi

echo "==> Installing to $DEST"
mkdir -p "$INSTALL_DIR"
STAGED="$INSTALL_DIR/.LDtk-new-$$.app"
ditto "$OUT" "$STAGED"
if [ -e "$DEST" ]; then
	OLD="$HOME/.Trash/LDtk $(date +%Y-%m-%d-%H%M%S).app"
	mv "$DEST" "$OLD"
	echo "Previous version moved to the Trash"
fi
mv "$STAGED" "$DEST"
echo "==> Done: $DEST"

CLI="$DEST/Contents/extraFiles/cli/ldtk-cli"
echo "To use the command line tool from anywhere (requires Node.js):"
echo "  mkdir -p ~/.local/bin && ln -sf \"$CLI\" ~/.local/bin/ldtk-cli"
