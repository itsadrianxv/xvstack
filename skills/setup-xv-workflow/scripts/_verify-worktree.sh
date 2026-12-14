#!/usr/bin/env bash
# Called from the Windows main checkout via:
#   wsl.exe -d __DISTRO__ --cd "<repo>" --exec bash scripts/_verify-worktree.sh <slot> [incremental|clean|cleanup] [verify-entry]
#   wsl.exe -d __DISTRO__ --cd "<repo>" --exec bash scripts/_verify-worktree.sh <slot> run -- <command> [args...]
# Mirrors the selected Windows worktree into ~/build/__PROJECT__/<slot>/src and runs the verify entry or targeted command.
set -euo pipefail

slot=${1:?missing worktree slot (main | features/<feature> | tickets/<feature>/<ticket> | branches/<path>)}
mode=${2:-incremental}

slug='[a-z0-9]+(-[a-z0-9]+)*'
if [[ $slot == main ]]; then
    source_dir=$PWD
elif [[ $slot =~ ^features/($slug)$ ]]; then
    source_dir="$PWD/.worktrees/feat/${BASH_REMATCH[1]}"
elif [[ $slot =~ ^tickets/($slug)/([0-9]+-$slug)$ ]]; then
    source_dir="$PWD/.worktrees/${slot#tickets/}"
elif [[ $slot =~ ^branches/([a-z0-9][a-z0-9/_-]*)$ && "/$slot/" != */../* ]]; then
    source_dir="$PWD/.worktrees/${slot#branches/}"
else
    echo "Invalid worktree slot: $slot" >&2
    exit 24
fi

root="$HOME/build/__PROJECT__"
target="$root/$slot"
[[ $(realpath -m -- "$target") == "$target" ]] || { echo "Unexpected mirror path: $target" >&2; exit 24; }
case $mode in incremental|clean|cleanup|run) ;; *) echo "Invalid mode: $mode" >&2; exit 24 ;; esac

mkdir -p "$root/.locks"
exec 9>"$root/.locks/${slot//\//_}.lock"
flock -w 1800 9 || exit 124

if [[ -e $target ]]; then
    [[ -f "$target/.source" && $(cat "$target/.source") == "$source_dir" ]] || {
        echo "Mirror belongs to another checkout or has no owner: $target" >&2
        echo "Expected owner: $source_dir" >&2
        echo "To reset this mirror slot, run: bash scripts/_verify-worktree.sh $slot cleanup" >&2
        exit 24
    }
fi

if [[ $mode == cleanup ]]; then
    rm -rf -- "$target"
    exit 0
fi

if [[ $mode == run ]]; then
    shift 2
    if [[ ${1:-} == "--" ]]; then
        shift
    fi
    if [[ $# -eq 0 ]]; then
        echo "Missing command after 'run --'" >&2
        exit 24
    fi
    [[ -d $source_dir ]] || {
        echo "Source worktree does not exist: $source_dir" >&2
        exit 24
    }
else
    entry=${3:-scripts/verify.sh}
    [[ -d $source_dir && $entry != /* && "/$entry/" != */../* && -f "$source_dir/$entry" ]] || {
        echo "Missing verification entry in $source_dir: $entry" >&2
        exit 24
    }
fi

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

if [[ $mode == run ]]; then
    export PATH="$HOME/.local/bin:$HOME/.bun/bin:$PATH"
    export NO_PROXY="${NO_PROXY:+${NO_PROXY},}127.0.0.1,localhost"
    export no_proxy="${no_proxy:+${no_proxy},}127.0.0.1,localhost"
    exec "$@"
fi

bash "$entry"
