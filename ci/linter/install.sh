#!/usr/bin/env bash
# Copyright (C) 2026 Thijs Eilander
# SPDX-License-Identifier: BSD-2-Clause
#
# ci/linter/install.sh -- install the tools that ci/linter/run-all.sh needs.
#
#   ci/linter/install.sh                        every tool
#   LINT_ONLY="ruff shellcheck" .../install.sh  only the tools of these checks
#
# apt for the distribution packages, pipx for the pinned Python tools, a pinned
# and verified binary for actionlint. The last two go to ~/.local/bin: put that on
# PATH first. Installs only what is missing. Exit: 0 done, else a step failed.
set -euo pipefail

cd "$(git rev-parse --show-toplevel)"
# Repository-owned KEY=value pin file.
# shellcheck disable=SC1091
source .github/versions.env

RUFF_VERSION=0.16.1
ACTIONLINT_VERSION=1.7.7

wanted() {
  local names
  read -rd '' -a names <<<"${LINT_ONLY:-$1}" || true # split as run-all.sh does
  case " ${names[*]} " in *" $1 "*) return 0 ;; *) return 1 ;; esac
}
missing() { wanted "$1" && ! command -v "$1" >/dev/null 2>&1; }

need_apt=()
for tool in flawfinder clang-tidy shellcheck cppcheck; do
  if missing "$tool"; then need_apt+=("$tool"); fi
done
if [ "${#need_apt[@]}" -gt 0 ]; then
  echo "install.sh: installing via apt: ${need_apt[*]}" >&2
  sudo apt-get -o DPkg::Lock::Timeout=120 update
  sudo apt-get -o DPkg::Lock::Timeout=120 install -y "${need_apt[@]}"
fi

# PEP 668 refuses a bare pip install into the system Python.
pip_tool() {
  echo "install.sh: installing $1" >&2
  if command -v pipx >/dev/null 2>&1; then
    pipx install --quiet --force "$1"
  else
    pip3 install --quiet --user --break-system-packages --upgrade "$1"
  fi
}
# A kept runner may still have the version from before a bump.
if wanted semgrep && [ "$(semgrep --version 2>/dev/null | head -1 || true)" != "$SEMGREP_VERSION" ]; then
  pip_tool "semgrep==$SEMGREP_VERSION"
fi
if wanted ruff && [ "$(ruff --version 2>/dev/null || true)" != "ruff $RUFF_VERSION" ]; then
  pip_tool "ruff==$RUFF_VERSION"
fi

if missing actionlint; then
  echo "install.sh: installing actionlint $ACTIONLINT_VERSION" >&2
  base="https://github.com/rhysd/actionlint/releases/download/v${ACTIONLINT_VERSION}"
  tarball="actionlint_${ACTIONLINT_VERSION}_linux_amd64.tar.gz"
  tmp="$(mktemp -d)"
  trap 'rm -rf "${tmp:?}"' EXIT
  curl -fsSL --retry 3 -o "$tmp/$tarball" "${base}/${tarball}"
  curl -fsSL --retry 3 -o "$tmp/checksums" "${base}/actionlint_${ACTIONLINT_VERSION}_checksums.txt"
  ( cd "$tmp" && grep " ${tarball}\$" checksums | sha256sum -c - )
  tar -xzf "$tmp/$tarball" -C "$tmp" actionlint
  # -D: a fresh runner image has no ~/.local/bin.
  install -D -m 0755 "$tmp/actionlint" "${HOME}/.local/bin/actionlint"
fi

echo "install.sh: done"
