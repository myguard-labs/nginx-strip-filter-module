#!/usr/bin/env bash
# Copyright (C) 2026 Thijs Eilander
# SPDX-License-Identifier: BSD-2-Clause
#
# ci/linter/run-all.sh -- single entry point for every linter this repo gates on.
#
#   ci/linter/run-all.sh                      every check
#   LINT_ONLY="ruff shellcheck" ... run-all.sh  only these
#   ci/linter/run-all.sh --list               print the check names
#
# CI runs this same script with a LINT_ONLY each: lint.yml for the scripts and the
# workflows, security-scanners.yml for the C sources. The thresholds are here, so a
# local pass predicts the remote result.
#
# clang-tidy needs NGINX_SRC_TREE: a configured nginx tree, for ngx_auto_config.h.
# `ci/tools/ci-build.sh nginx "" module` makes one in .build/. Without it the
# script reports a missing prerequisite, not a pass.
#
# There is no clang-format check: this repo has no agreed .clang-format.
#
# Exit: 0 clean, 1 at least one finding, 2 a tool or prerequisite is missing, a
# scanner crashed or LINT_ONLY names an unknown check.
#
# Extend: add the name to CHECKS and to LINT_ONLY in one of the two workflows, then
# a check_<name> function that returns 1 on a finding and exits 2 when it cannot run.
set -euo pipefail

cd "$(git rev-parse --show-toplevel)"

CHECKS="cppcheck flawfinder semgrep clang-tidy shellcheck actionlint ci-ports docs-drift sync-stamp flush-bound ruff"
if [ "${1:-}" = "--list" ]; then
  printf '%s\n' "$CHECKS" | tr ' ' '\n'
  exit 0
fi

read -rd '' -a selected <<<"${LINT_ONLY:-$CHECKS}" || true # no final NUL
[ "${#selected[@]}" -gt 0 ] || { echo "run-all.sh: LINT_ONLY names no check" >&2; exit 2; }
missing=()
for check in "${selected[@]}"; do
  case " $CHECKS " in
    *" $check "*) ;;
    *) echo "run-all.sh: unknown check in LINT_ONLY: $check" >&2; exit 2 ;;
  esac
  case "$check" in
    ci-ports | docs-drift | sync-stamp | flush-bound) ;; # python3 and bash
    *) command -v "$check" >/dev/null 2>&1 || missing+=("$check") ;;
  esac
done
if [ "${#missing[@]}" -gt 0 ]; then
  echo "run-all.sh: missing required tool(s): ${missing[*]}" >&2
  echo "run-all.sh: run ci/linter/install.sh first" >&2
  exit 2
fi

check_cppcheck() {
  cppcheck --enable=warning,performance,portability --error-exitcode=1 \
    --suppress=missingIncludeSystem --suppress=normalCheckLevelMaxBranches \
    --suppress=unusedFunction src/*.c
}

# Lists every risky name, blocks at level 4 and up.
check_flawfinder() {
  flawfinder --minlevel=1 --error-level=4 src/*.c
}

# --jobs=1: with more, semgrep runs out of io_uring memory on a busy host.
# Exit 1 is a finding, anything else but 0 is a crash or an unreachable rule set.
check_semgrep() {
  local rc=0
  semgrep scan --jobs=1 --config p/c --config p/security-audit \
    --severity=WARNING --severity=ERROR --error src/*.c || rc=$?
  if [ "$rc" -gt 1 ]; then
    echo "run-all.sh: semgrep failed (exit $rc), not a finding" >&2
    exit 2
  fi
  return "$rc"
}

check_clang-tidy() {
  local n="${NGINX_SRC_TREE:-}" f rc=0
  if [ ! -f "$n/objs/ngx_auto_config.h" ]; then
    echo "run-all.sh: NGINX_SRC_TREE is not a configured nginx tree; see the header" >&2
    return 2
  fi
  local includes=(
    "-I$n/src/core" "-I$n/src/event" "-I$n/src/event/modules"
    "-I$n/src/event/quic" "-I$n/src/os/unix" "-I$n/objs"
    "-I$n/src/http" "-I$n/src/http/modules" "-I$n/src/http/v2"
    "-I$PWD" "-I/usr/include"
  )
  for f in src/*.c; do
    clang-tidy "$f" \
      --checks='-*,cert-*,clang-analyzer-security.*,-clang-analyzer-security.insecureAPI.DeprecatedOrUnsafeBufferHandling' \
      --warnings-as-errors='*' -- "${includes[@]}" || rc=1
  done
  return "$rc"
}

# Every tracked script: by extension, and by shebang for one without extension
# (.githooks/pre-commit).
check_shellcheck() {
  local files
  mapfile -d '' files < <(
    {
      git ls-files -z '*.sh' '*.bash'
      git grep -zlI -E '^#!.*\b(ba)?sh\b' -- ':!*.sh' ':!*.bash'
    } | sort -zu
  )
  [ "${#files[@]}" -gt 0 ] || { echo "run-all.sh: no shell scripts found" >&2; exit 2; }
  shellcheck "${files[@]}"
}

check_actionlint() { actionlint .github/workflows/*.yml; }

# Runtime jobs declare TEST_BASE_PORT.
check_ci-ports() { bash ci/linter/lint-ci-ports.sh; }

# The table in .github/CI.md and .github/workflows/ name the same files.
check_docs-drift() { bash ci/linter/lint-docs-drift.sh; }

# The `# sync-sha:` stamps are current, so --list shows the real drift.
check_sync-stamp() { bash ci/tools/sync-stamp.sh --check; }

# The ngx_http_strip_flush() copy loop stays bounded by its source.
check_flush-bound() { python3 ci/tools/check-flush-bound.py; }

check_ruff() {
  local files
  mapfile -d '' files < <(git ls-files -z '*.py')
  [ "${#files[@]}" -gt 0 ] || { echo "run-all.sh: no Python files found" >&2; exit 2; }
  ruff check "${files[@]}"
}

findings=() unable=()
for check in "${selected[@]}"; do
  echo "== $check =="
  rc=0
  ( "check_$check" ) || rc=$?
  case "$rc" in
    0) ;;
    2) unable+=("$check") ;;
    *) findings+=("$check") ;;
  esac
done

if [ "${#findings[@]}" -gt 0 ]; then
  echo "run-all.sh: findings: ${findings[*]}" >&2
fi
if [ "${#unable[@]}" -gt 0 ]; then
  echo "run-all.sh: could not run: ${unable[*]}" >&2
fi
[ "${#findings[@]}" -eq 0 ] || exit 1
[ "${#unable[@]}" -eq 0 ] || exit 2
echo "run-all.sh: clean (${selected[*]})"
