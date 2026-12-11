#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TARGET_DIR="${OPENRIG_HOME:-$HOME/.openrig}/community-harnesses"

mkdir -p "$TARGET_DIR"

# The launcher and protocol doc carry no machine-specific paths, so symlink
# them: this repo stays the single source of truth and edits go live at once.
for f in openrig-kimchi-launch kimchi-tui-protocol.md; do
  ln -sf "$SCRIPT_DIR/$f" "$TARGET_DIR/$f"
  echo "linked $TARGET_DIR/$f -> $SCRIPT_DIR/$f"
done

# kimchi-tui.yaml is rendered, not symlinked: its `command:` must be the
# absolute path of THIS checkout's launcher, which differs per machine.
# Re-run setup.sh after moving the checkout.
sed "s|__PRESET_DIR__|$SCRIPT_DIR|g" "$SCRIPT_DIR/kimchi-tui.yaml" > "$TARGET_DIR/kimchi-tui.yaml"
echo "rendered $TARGET_DIR/kimchi-tui.yaml (command -> $SCRIPT_DIR/openrig-kimchi-launch)"
