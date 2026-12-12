#!/usr/bin/env bash
# Install Mojo, Jupyter, Trealla, and the Material Grammar kernel.
set -euo pipefail
cd "$(dirname "$0")"

if ! command -v cc >/dev/null 2>&1 && ! command -v clang >/dev/null 2>&1 && ! command -v gcc >/dev/null 2>&1; then
  echo "A C compiler is required. On macOS run: xcode-select --install" >&2
  exit 1
fi

if ! command -v pixi >/dev/null 2>&1; then
  echo "Installing Pixi..."
  curl -fsSL https://pixi.sh/install.sh | bash
  export PATH="${HOME}/.pixi/bin:${PATH}"
fi

if ! command -v pixi >/dev/null 2>&1; then
  echo "Pixi was installed, but it is not on PATH yet. Open a new terminal and run ./install.sh again." >&2
  exit 1
fi

pixi run install

echo
echo "Installed. In Jupyter, choose the \"Material Grammar\" kernel."
echo "To open the example notebook: pixi run lab"
