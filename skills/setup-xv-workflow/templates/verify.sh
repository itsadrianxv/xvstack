#!/usr/bin/env bash
# Repository verification entry invoked inside WSL by scripts/_verify-worktree.sh.
# Current directory is the synced source mirror; $XV_BUILD_DIR is the isolated build directory.
# Customize the steps below for your toolchain and commit this file to the repository.
set -euo pipefail

BUILD_DIR="${XV_BUILD_DIR:-$PWD/build}"
mkdir -p "$BUILD_DIR"

echo "Running verification in $PWD (build dir: $BUILD_DIR, mode: ${XV_VERIFY_MODE:-incremental})"

# Example steps (replace with your project's actual commands):
# 1. Install / sync dependencies
# 2. Format / lint / typecheck
# 3. Build
# 4. Run test suite

echo "VERIFY PASS"
