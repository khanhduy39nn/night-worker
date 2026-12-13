#!/bin/bash
# Copies the app to /Applications and links the CLI into ~/.local/bin.
set -euo pipefail
cd "$(dirname "$0")/.."
NAME="${APP_NAME:-Night Worker}"
[ -d "build/$NAME.app" ] || scripts/build-app.sh
rm -rf "/Applications/$NAME.app"
cp -R "build/$NAME.app" /Applications/
mkdir -p "$HOME/.local/bin"
ln -sf "/Applications/$NAME.app/Contents/Helpers/nightworker" "$HOME/.local/bin/nightworker"
echo "Installed /Applications/$NAME.app"
echo "CLI: $HOME/.local/bin/nightworker (add ~/.local/bin to PATH if needed)"
