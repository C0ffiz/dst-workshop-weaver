#!/bin/sh
# Workshop Weaver companion for Linux and macOS: installs, updates and uninstalls the part that runs outside the game.
#   curl -fsSL https://raw.githubusercontent.com/C0ffiz/dst-workshop-weaver/main/install.sh | sh
# The mod itself comes from the Steam Workshop. This puts the companion in ~/.local/share/workshop-weaver; it needs Node.js 18 or newer.
# Where it is already installed, it asks whether to update or to uninstall. Your data (the state folder) is never touched.
# Exit code: 0 done, 1 gave up, 2 error.
set -eu
dir=${WW_DIR:-$HOME/.local/share/workshop-weaver}
from=${WW_FROM:-https://github.com/C0ffiz/dst-workshop-weaver/archive/refs/heads/main.tar.gz}
tty=${WW_TTY:-/dev/tty} # the script itself may come through stdin, so the answers do not
fail() { echo "It did not work, and the mod in the game is as it was. $1" >&2; exit 2; }

command -v node >/dev/null 2>&1 || fail "The companion needs Node.js 18 or newer: https://nodejs.org"
[ "$(node -p 'process.versions.node.split(".")[0]')" -ge 18 ] || fail "Node.js here is $(node --version), and the companion needs 18 or newer."
exec 3<"$tty" || fail "Run this in a terminal."

setup=$dir/workspace/setup.mjs
mode=first
if [ -f "$setup" ]; then
    mode=updated
    printf 'The companion is already installed in %s\n\n  1  Update\n  2  Uninstall\n  3  Cancel\n\n' "$dir"
    while :; do
        printf '1, 2 or 3 (Enter = 1): '
        read -r a <&3 || a=3
        case $a in '' | 1) break ;; 2) mode=uninstall; break ;; 3) exit 1 ;; esac
    done
fi

if [ "$mode" = uninstall ]; then
    node "$setup" close
    node "$setup" uninstall --all <&3 || fail "Something could not be taken out. Nothing in $dir was deleted."
    for i in "$dir"/* "$dir"/.[!.]*; do
        case ${i##*/} in state | old-copy) ;; *) rm -rf "$i" ;; esac
    done
    printf '\nUninstalled. The mod keeps working in the game without it. Your data stays in %s/state\n' "$dir"
    exit 0
fi

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
echo 'Downloading the companion...'
case $from in
    http*) curl -fsSL "$from" -o "$tmp/w.tar.gz" || fail "The download failed." ;;
    *) cp "$from" "$tmp/w.tar.gz" ;;
esac
mkdir "$tmp/x"
tar -xzf "$tmp/w.tar.gz" --strip-components=1 -C "$tmp/x" || fail "The download arrived damaged. Run this again."
[ -f "$tmp/x/workspace/setup.mjs" ] || fail "The download does not have the companion in it."

[ "$mode" = first ] || node "$setup" close
mkdir -p "$dir"
for i in "$tmp/x"/* "$tmp/x"/.[!.]*; do
    name=${i##*/}
    case $name in
        oficina | tests | images | modmain.lua | modicon.* | Links.txt | .git* | *.ps1 | *.bat) continue ;; # the game and Windows parts
        state) [ ! -d "$dir/state" ] || continue ;;
    esac
    [ -e "$i" ] || continue
    rm -rf "${dir:?}/$name"
    cp -R "$i" "$dir/$name"
done
node "$setup" "$mode" <&3
