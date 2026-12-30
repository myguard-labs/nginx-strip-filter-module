#!/usr/bin/env bash
# Copyright (C) 2026 Thijs Eilander
# SPDX-License-Identifier: BSD-2-Clause
#
# ci/linter/run-all.sh: CI selects its checks by name in two workflows, so a check
# in neither list would silently not run. A finding, a missing tool and a wrong
# name must each be red.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "${work:?}"' EXIT
fail() { echo "FAIL: $1" >&2; exit 1; }

cd "$root"
selected="$(sed -n 's/^ *LINT_ONLY: //p' .github/workflows/{lint,security-scanners}.yml | tr ' ' '\n' | sort)"
[ "$selected" = "$(ci/linter/run-all.sh --list | sort)" ] \
    || fail "lint.yml and security-scanners.yml together do not run every check exactly once"

repo="$work/repo"
mkdir -p "$repo/ci/linter" "$work/empty"
cp ci/linter/run-all.sh "$repo/ci/linter/"
git -C "$repo" init -q
printf '#!/bin/sh\necho ok\n' >"$repo/good"
git -C "$repo" add -A

# want NAME EXIT LINT_ONLY
want() {
    local rc=0
    (cd "$repo" && LINT_ONLY="$3" ci/linter/run-all.sh) >"$work/out" 2>&1 || rc=$?
    [ "$rc" -eq "$2" ] || { cat "$work/out" >&2; fail "$1: exit $rc, want $2"; }
}
want "clean scripts" 0 shellcheck
want "an unknown check" 2 "shellcheck shelcheck"
want "an unknown check on the second line" 2 $'shellcheck\nshelcheck'
want "no check at all" 2 " "
NGINX_SRC_TREE='' want "clang-tidy without a configured tree" 2 clang-tidy
printf '#!/bin/sh\necho \044%s\n' 1 >"$repo/bad"
git -C "$repo" add -A
want "a finding in a script without extension" 1 shellcheck
PATH="$work/empty:/usr/bin:/bin" want "a check that cannot run" 2 ruff
echo "run-all: ok"
