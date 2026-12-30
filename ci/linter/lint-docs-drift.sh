#!/usr/bin/env bash
# Copyright (C) 2026 Thijs Eilander
# SPDX-License-Identifier: BSD-2-Clause
#
# ci/linter/lint-docs-drift.sh -- the table in .github/CI.md and
# .github/workflows/ must describe the same pipeline, in both directions:
#
#   * a workflow added with no row is a gate nobody knows exists, so
#     nobody notices when a later refactor deletes it;
#   * a row naming a workflow that does not exist is a documented guarantee this
#     repo does not actually have.
#
# Exit codes (matches the run-all.sh contract):
#   0 -- every workflow has a row, every row names a workflow
#   1 -- drift found in either direction
#   2 -- prerequisite missing (python3/PyYAML), preventing verification
#
# Every workflow gets a row, ci.yml and bump.yml included. For one that should not
# be documented, add it to EXCLUDE_FROM_TABLE below and say why.
#
# Usage: ci/linter/lint-docs-drift.sh

set -euo pipefail

cd "$(git rev-parse --show-toplevel)"

if ! command -v python3 >/dev/null 2>&1; then
  echo "lint-docs-drift: python3 not found; cannot verify" >&2
  exit 2
fi

python3 - "$@" <<'PYEOF'
import pathlib
import re
import sys

ROOT = pathlib.Path(".")
WORKFLOWS_DIR = ROOT / ".github" / "workflows"
DOC = ROOT / ".github" / "CI.md"

EXCLUDE_FROM_TABLE: set[str] = set()

if not WORKFLOWS_DIR.is_dir():
    print("lint-docs-drift: no .github/workflows/ directory", file=sys.stderr)
    sys.exit(2)

if not DOC.is_file():
    print("lint-docs-drift: no .github/CI.md", file=sys.stderr)
    sys.exit(2)

names = {p.name for p in WORKFLOWS_DIR.glob("*.yml")} | {
    p.name for p in WORKFLOWS_DIR.glob("*.yaml")
}
if not names:
    print("lint-docs-drift: no workflow files found -- unexpected", file=sys.stderr)
    sys.exit(2)

text = DOC.read_text(encoding="utf-8")

# Table rows: | `name.yml` | ... -- the first backtick-quoted cell of each row, so
# a workflow that is only mentioned in the text does not count.
table_names = set(re.findall(r"^\|\s*`([\w.-]+\.ya?ml)`", text, re.MULTILINE))

errors = []

undocumented = sorted((names - EXCLUDE_FROM_TABLE) - table_names)
for name in undocumented:
    errors.append(
        f"{name} exists under .github/workflows/ but has no row in "
        ".github/CI.md -- an undocumented gate"
    )

dangling = sorted(table_names - names)
for name in dangling:
    errors.append(
        f".github/CI.md names {name}, which does not exist under "
        ".github/workflows/ -- a dead row"
    )

if errors:
    print("lint-docs-drift: FAIL", file=sys.stderr)
    for e in errors:
        print(f"  - {e}", file=sys.stderr)
    sys.exit(1)

print(f"lint-docs-drift: clean -- {len(names)} workflow(s), all documented")
sys.exit(0)
PYEOF
