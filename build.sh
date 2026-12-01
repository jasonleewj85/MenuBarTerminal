#!/bin/zsh
set -e

DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$DIR"

echo "==> Building native SwiftTerm terminal package..."
swift build -c release

echo "==> Packaging MiniTerminal.app bundle..."
BIN_SRC="$(find "$DIR/.build/out" -type f -name "MenuBarTerminalPackage" | grep "Release/MenuBarTerminalPackage$" | head -n 1)"

if [ -z "$BIN_SRC" ]; then
    # Fallback to standard swiftpm build path
    BIN_SRC="$DIR/.build/arm64-apple-macosx/release/MenuBarTerminalPackage"
fi

mkdir -p "$DIR/MiniTerminal.app/Contents/MacOS"
mkdir -p "$DIR/MiniTerminal.app/Contents/Resources"
cp "$BIN_SRC" "$DIR/MiniTerminal.app/Contents/MacOS/MenuBarTerminal"
chmod +x "$DIR/MiniTerminal.app/Contents/MacOS/MenuBarTerminal"
cp "$DIR/Info.plist" "$DIR/MiniTerminal.app/Contents/Info.plist"
if [ -f "$DIR/AppIcon.icns" ]; then
    cp "$DIR/AppIcon.icns" "$DIR/MiniTerminal.app/Contents/Resources/AppIcon.icns"
fi

echo "==> Ad-hoc signing (No Apple Developer account needed)..."
codesign --force --deep --sign - "$DIR/MiniTerminal.app"

echo "==> Done! MiniTerminal.app is ready."
