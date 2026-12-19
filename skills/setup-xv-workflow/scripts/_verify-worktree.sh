#!/usr/bin/env bash
# Called from the Windows main checkout via:
#   wsl.exe -d __DISTRO__ --cd "<repo>" --exec bash scripts/_verify-worktree.sh <slot> [mode] [args...]
# Modes:
#   incremental [entry] [entry-args...]  Mirror worktree, check UTF-8/LF hygiene, run verify entry (default scripts/verify.sh).
#   clean       [entry] [entry-args...]  Cold mirror, check UTF-8/LF hygiene, run verify entry.
#   hygiene                              Check UTF-8 (no BOM) and LF on repo-bound text files in the worktree (fast, no build).
#   run           -- <cmd...>            Alias for sync-exec -- <cmd...>.
#   sync-exec     -- <cmd...>            Mirror worktree under per-slot flock only, export env, exec command.
#   exec          -- <cmd...>            Run command in existing mirror without rsync (fails if not yet synced).
#   sync-exec-b64 <base64-bash>          Mirror worktree and run base64-encoded bash snippet (used by scripts/_wsl-run.ps1).
#   exec-b64      <base64-bash>          Run base64-encoded bash snippet in existing mirror without rsync.
#   cleanup                              Remove mirror directory for <slot>.
set -euo pipefail

slot=${1:?missing worktree slot (main | features/<feature> | tickets/<feature>/<ticket> | branches/<path>)}
mode=${2:-incremental}
shift $(( $# >= 2 ? 2 : $# ))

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
case $mode in
    incremental|clean|hygiene|run|sync-exec|exec|sync-exec-b64|exec-b64|cleanup) ;;
    *) echo "Invalid mode: $mode" >&2; exit 24 ;;
esac

check_hygiene() {
    local check_dir=$1
    if ! command -v python3 >/dev/null 2>&1; then
        return 0
    fi
    python3 - "$check_dir" <<'PY'
import os, sys
from pathlib import Path

root = Path(sys.argv[1])
skip_dirs = {
    ".git", ".worktrees", ".scratch", ".agents", "tmp", "build", "target",
    "node_modules", "data",
}
skip_rel_prefixes = ("docs/adr/", "docs/agents/", "docs/TODO/", "scripts/_")
skip_rel_exact = {"AGENTS.md", "HINTS.md", "GLOSSARY.md", ".env"}

violations = []
checked = 0
for dirpath, dirnames, filenames in os.walk(root):
    rel_dir = Path(dirpath).relative_to(root).as_posix()
    dirnames[:] = [
        d for d in sorted(dirnames)
        if d not in skip_dirs
        and not ((f"{rel_dir}/{d}/" if rel_dir != "." else f"{d}/").startswith(skip_rel_prefixes))
    ]
    for fn in sorted(filenames):
        if fn.startswith(".env.") or fn in (".source",):
            continue
        rel = fn if rel_dir == "." else f"{rel_dir}/{fn}"
        if rel in skip_rel_exact or rel.startswith(skip_rel_prefixes):
            continue
        p = Path(dirpath) / fn
        if p.is_symlink():
            continue
        raw = p.read_bytes()
        if b"\x00" in raw[:8192]:
            continue
        checked += 1
        errs = []
        if raw.startswith(b"\xef\xbb\xbf"):
            errs.append("UTF-8 BOM")
        if b"\r" in raw:
            errs.append("CR/CRLF")
        try:
            raw.decode("utf-8")
        except UnicodeDecodeError as e:
            errs.append(f"invalid UTF-8 at byte {e.start}")
        if errs:
            violations.append(f"  {rel}: {', '.join(errs)}")

if violations:
    print(f"HYGIENE FAIL ({len(violations)} file(s) out of {checked}):", file=sys.stderr)
    print("\n".join(violations), file=sys.stderr)
    sys.exit(22)
print(f"HYGIENE OK ({checked} text files: UTF-8 no-BOM, LF)")
PY
}

sync_mirror() {
    local src=$1
    local dst_root=$2
    [[ ! -L "$dst_root/src" && ! -L "$dst_root/build" ]] || exit 24
    mkdir -p "$dst_root/src" "$dst_root/build"
    rsync -a --checksum --delete \
        --exclude='/.git' \
        --exclude='/.worktrees/' \
        --exclude='/.scratch/' \
        --exclude='/.agents/' \
        --exclude='/tmp/' \
        --exclude='/build/' \
        --exclude='/AGENTS.md' \
        --exclude='/HINTS.md' \
        --exclude='/GLOSSARY.md' \
        --exclude='/.env' \
        --exclude='/.env.*' \
        --exclude='/docs/adr/' \
        --exclude='/docs/agents/' \
        --exclude='/docs/TODO/' \
        --exclude='/scripts/_*' \
        "$src/" "$dst_root/src/"
}

export_exec_env() {
    local dst_root=$1
    export PATH="$HOME/.local/bin:$HOME/.bun/bin:$HOME/.cargo/bin:$PATH"
    export NO_PROXY="${NO_PROXY:+${NO_PROXY},}127.0.0.1,localhost"
    export no_proxy="${no_proxy:+${no_proxy},}127.0.0.1,localhost"
    export XV_BUILD_DIR="$dst_root/build"
    mkdir -p "$XV_BUILD_DIR"
}

if [[ $mode == hygiene ]]; then
    [[ -d $source_dir ]] || { echo "Missing worktree directory: $source_dir" >&2; exit 24; }
    check_hygiene "$source_dir"
    exit 0
fi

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

[[ -d $source_dir ]] || { echo "Missing worktree directory: $source_dir" >&2; exit 24; }

if [[ $mode == run || $mode == sync-exec || $mode == exec || $mode == sync-exec-b64 || $mode == exec-b64 ]]; then
    if [[ $mode == run || $mode == sync-exec || $mode == sync-exec-b64 ]]; then
        mkdir -p "$target"
        printf '%s\n' "$source_dir" > "$target/.source"
        sync_mirror "$source_dir" "$target"
    else
        [[ -d "$target/src" ]] || {
            echo "Mirror not initialized yet for $slot; run without -NoSync (sync-exec) first." >&2
            exit 24
        }
    fi

    cd "$target/src"
    export_exec_env "$target"
    if [[ $mode == sync-exec-b64 || $mode == exec-b64 ]]; then
        b64=${1:?missing base64 command payload}
        script_body=$(printf '%s' "$b64" | base64 -d)
        exec bash -euo pipefail -c "$script_body"
    else
        if [[ ${1:-} == "--" ]]; then shift; fi
        [[ $# -gt 0 ]] || { echo "Missing command to execute for mode '$mode'" >&2; exit 24; }
        exec "$@"
    fi
fi

# incremental / clean verification modes
entry=${1:-scripts/verify.sh}
if [[ $# -gt 0 ]]; then shift; fi
[[ $entry != /* && "/$entry/" != */../* && -f "$source_dir/$entry" ]] || {
    echo "Missing verification entry in $source_dir: $entry" >&2
    exit 24
}

mkdir -p "$target"
printf '%s\n' "$source_dir" > "$target/.source"

build_root=$target
if [[ $mode == clean ]]; then
    build_root=$(mktemp -d "$root/clean-XXXXXX")
    trap 'rm -rf -- "$build_root"' EXIT
fi

sync_mirror "$source_dir" "$build_root"
check_hygiene "$build_root/src"

cd "$build_root/src"
export XV_BUILD_DIR="$build_root/build"
export XV_VERIFY_MODE="$mode"
bash "$entry" "$@"
