#!/usr/bin/env bash
# Called from the Windows main checkout via:
#   wsl.exe -d __DISTRO__ --cd "<repo>" --exec bash scripts/_verify-worktree.sh <slot> [incremental|clean|cleanup] [verify-entry]
# Mirrors the selected Windows worktree into ~/build/__PROJECT__/<slot>/src and runs the repo's verify entry.
set -euo pipefail

slot=${1:?missing worktree slot (main | features/<feature> | tickets/<feature>/<ticket>)}
mode=${2:-incremental}
entry=${3:-scripts/verify.sh}

slug='[a-z0-9]+(-[a-z0-9]+)*'
if [[ $slot == main ]]; then
    source_dir=$PWD
elif [[ $slot =~ ^features/($slug)$ ]]; then
    source_dir="$PWD/.worktrees/feat/${BASH_REMATCH[1]}"
elif [[ $slot =~ ^tickets/($slug)/([0-9]+-$slug)$ ]]; then
    source_dir="$PWD/.worktrees/${slot#tickets/}"
else
    echo "Invalid worktree slot: $slot" >&2
    exit 24
fi

root="$HOME/build/__PROJECT__"
target="$root/$slot"
[[ $(realpath -m -- "$target") == "$target" ]] || { echo "Unexpected mirror path: $target" >&2; exit 24; }
case $mode in incremental|clean|cleanup) ;; *) echo "Invalid mode: $mode" >&2; exit 24 ;; esac

mkdir -p "$root/.locks"
exec 9>"$root/.locks/${slot//\//_}.lock"
flock -w 1800 9 || exit 124

if [[ -e $target ]]; then
    [[ -f "$target/.source" && $(cat "$target/.source") == "$source_dir" ]] || {
        echo "Mirror belongs to another checkout or has no owner: $target" >&2
        exit 24
    }
fi

if [[ $mode == cleanup ]]; then
    rm -rf -- "$target"
    exit 0
fi

[[ -d $source_dir && $entry != /* && "/$entry/" != */../* && -f "$source_dir/$entry" ]] || {
    echo "Missing verification entry in $source_dir: $entry" >&2
    exit 24
}

mkdir -p "$target"
printf '%s\n' "$source_dir" > "$target/.source"

build_root=$target
if [[ $mode == clean ]]; then
    build_root=$(mktemp -d "$target/cold.XXXXXXXX")
    trap 'rm -rf -- "$build_root"' EXIT
fi

[[ ! -L "$build_root/src" && ! -L "$build_root/build" ]] || exit 24
mkdir -p "$build_root/src" "$build_root/build"

rsync -a --checksum --delete \
    --exclude='/.git' \
    --exclude='/.worktrees/' \
    --exclude='/.scratch/' \
    --exclude='/.agents/' \
    --exclude='/tmp/' \
    --exclude='/build/' \
    --exclude='/AGENTS.md' \
    --exclude='/HINTS.md' \
    "$source_dir/" "$build_root/src/"

cd "$build_root/src"
export XV_BUILD_DIR="$build_root/build"
export XV_VERIFY_MODE="$mode"
bash "$entry"
