#!/usr/bin/env bash
# Install claude-or, a wrapper that runs Claude Code against OpenRouter.
#
# One-line install (downloads the latest version from GitHub):
#
#   curl -fsSL https://raw.githubusercontent.com/bytegeist404/claude-or/main/install.sh | bash
#
# The same script also works from a git checkout:  bash install.sh
#
# Options:
#   --dir DIR      install directory        (default: ~/.local/share/claude-or)
#   --bin DIR      directory for the symlink (default: ~/.local/bin)
#   --config DIR   settings directory        (default: ~/.config/claude-or)
#   --uninstall    remove the installation (settings are kept)
#   -h, --help     show this text

set -euo pipefail

REPO_URL="https://github.com/bytegeist404/claude-or"
INSTALL_DIR="${HOME}/.local/share/claude-or"
BIN_DIR="${HOME}/.local/bin"
CONFIG_DIR="${HOME}/.config/claude-or"
UNINSTALL=0

while [ $# -gt 0 ]; do
    case "$1" in
        --dir)        INSTALL_DIR="${2:?--dir needs a path}"; shift 2 ;;
        --bin)        BIN_DIR="${2:?--bin needs a path}"; shift 2 ;;
        --config)     CONFIG_DIR="${2:?--config needs a path}"; shift 2 ;;
        --uninstall)  UNINSTALL=1; shift ;;
        -h|--help)
            if [ -f "$0" ]; then
                sed -n '2,16p' "$0" | sed 's/^# \{0,1\}//'
            else
                echo "usage: install.sh [--dir DIR] [--bin DIR] [--config DIR] [--uninstall]"
                echo "see README.md in the claude-or repository for details"
            fi
            exit 0 ;;
        *) echo "install.sh: unknown option: $1 (see --help)" >&2; exit 1 ;;
    esac
done

if [ "$UNINSTALL" = 1 ]; then
    # Never delete the directory this script itself is running from.
    self="$(realpath "$0" 2>/dev/null || true)"
    if [ -n "$self" ] && [ -f "$self" ]; then
        case "$self" in
            "$INSTALL_DIR"/*)
                echo "install.sh: refusing to uninstall from inside $INSTALL_DIR" >&2
                echo "              run it from a checkout or pipe it from the web instead" >&2
                exit 1 ;;
        esac
    fi
    rm -f "$BIN_DIR/claude-or"
    rm -rf "$INSTALL_DIR"
    echo "removed $INSTALL_DIR and $BIN_DIR/claude-or"
    echo "note: settings were kept at $CONFIG_DIR"
    echo "      delete that directory too if you want your API key gone"
    exit 0
fi

# Where do the files come from?  If this script is running from a checkout
# of the repo, use the files next to it; otherwise download a tarball.
SRC=""
if [ -f "$0" ]; then
    d="$(cd "$(dirname "$0")" && pwd)"
    if [ -f "$d/claude-or" ] && [ -f "$d/openrouter.settings.json.example" ]; then
        SRC="$d"
    fi
fi
if [ -z "$SRC" ]; then
    tmp="$(mktemp -d)"
    trap 'rm -rf "$tmp"' EXIT
    url="$REPO_URL/archive/refs/heads/main.tar.gz"
    echo "downloading $url"
    if command -v curl >/dev/null 2>&1; then
        curl -fsSL "$url" -o "$tmp/claude-or.tar.gz"
    elif command -v wget >/dev/null 2>&1; then
        wget -qO "$tmp/claude-or.tar.gz" "$url"
    else
        echo "install.sh: need curl or wget to download the repo" >&2
        exit 1
    fi
    tar -xzf "$tmp/claude-or.tar.gz" -C "$tmp"
    SRC="$(find "$tmp" -mindepth 1 -maxdepth 1 -type d | head -n 1)"
    if [ -z "$SRC" ] || [ ! -f "$SRC/claude-or" ]; then
        echo "install.sh: download did not contain the expected files" >&2
        exit 1
    fi
fi

command -v python3 >/dev/null 2>&1 || {
    echo "install.sh: python3 not found -- install it first" >&2; exit 1; }

mkdir -p "$INSTALL_DIR" "$BIN_DIR" "$CONFIG_DIR"
install -m 755 "$SRC/claude-or" "$INSTALL_DIR/claude-or"
for f in README.md LICENSE openrouter.settings.json.example; do
    [ -f "$SRC/$f" ] && install -m 644 "$SRC/$f" "$INSTALL_DIR/$f"
done
ln -sfn "$INSTALL_DIR/claude-or" "$BIN_DIR/claude-or"

if [ ! -f "$CONFIG_DIR/settings.json" ]; then
    install -m 600 "$SRC/openrouter.settings.json.example" "$CONFIG_DIR/settings.json"
    echo "created $CONFIG_DIR/settings.json"
    echo "  -> edit it and replace the placeholder with your OpenRouter API key"
else
    echo "kept existing $CONFIG_DIR/settings.json"
fi

echo "installed: $BIN_DIR/claude-or -> $INSTALL_DIR/claude-or"
case ":$PATH:" in
    *":$BIN_DIR:"*) ;;
    *) echo "note: $BIN_DIR is not in your PATH -- add it or call $BIN_DIR/claude-or directly" ;;
esac
command -v claude >/dev/null 2>&1 ||
    echo "note: the 'claude' CLI (Claude Code) was not found on PATH -- install it from https://claude.com/claude-code"
echo "done. run 'claude-or --help' to get started"
