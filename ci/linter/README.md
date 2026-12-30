# ci/linter — local lint gate

Mirrors the cheap half of remote CI so a push does not burn a round-trip on a
finding a local tool could have named in two seconds. `run-all.sh` is the
single entry point — every script here is standalone and can also be run
directly. `.githooks/pre-commit` runs `pre-commit` (see
[CONTRIBUTING.md](../../CONTRIBUTING.md) for how to enable it), which is a
separate, overlapping gate — see "Two overlapping local gates" below.

## Layout

| File | Covers | Gate |
|---|---|---|
| `install.sh` | — | installs every tool `run-all.sh` needs: apt (flawfinder, clang-tidy, shellcheck, cppcheck) → pipx/pip3 (pinned semgrep and ruff) → pinned checksummed binary (actionlint) |
| `run-all.sh` | `src/*.c`, every tracked shell and Python script, `.github/workflows/*.yml` | runs every check below, reports once |
| `lint-ci-ports.sh` | `.github/workflows/*.yml` | every job that starts Test::Nginx or the runtime suite declares `TEST_BASE_PORT` |
| `lint-docs-drift.sh` | `.github/workflows/*.yml`, `.github/CI.md` | every workflow has a row in the table, and every row names a workflow that exists |

`run-all.sh` itself also gates, without a separate wrapper script:

- **cppcheck** (`src/*.c`, warning, performance, portability)
- **flawfinder** (`src/*.c`, blocks at level 4)
- **semgrep** (`src/*.c`, `p/c` + `p/security-audit`, blocks at `>=WARNING`; a semgrep crash exits `2` and never reads as "clean")
- **clang-tidy** (`src/*.c`, `cert-*`, `clang-analyzer-security.*`) — needs `NGINX_SRC_TREE`, see below
- **shellcheck** (every severity; every tracked script, by extension or by shebang)
- **actionlint** (`.github/workflows/*.yml`, syntax, expressions and the shell in `run:`)
- **sync-stamp** (the `# sync-sha:` stamps of the `.github/` files are current)
- **flush-bound** (`ngx_http_strip_flush()` copies no more than its source holds)
- **ruff** (every tracked `*.py`)

## Install

```bash
ci/linter/install.sh
```

Idempotent — installs only what is missing or has another version than the pin.
semgrep, ruff and actionlint go to `~/.local/bin` (make sure that is on `PATH`).

## Enable the pre-commit hook

See [CONTRIBUTING.md](../../CONTRIBUTING.md#local-checks-before-you-push) for
how to wire `.githooks/pre-commit` via `core.hooksPath`. That hook runs the
`pre-commit` framework (`.pre-commit-config.yaml`), which overlaps with but is
not identical to `run-all.sh` — see below.

## Use it

```bash
bash ci/tools/ci-build.sh nginx "" module       # once: a configured nginx for clang-tidy
NGINX_SRC_TREE=$PWD/.build/nginx-VERSION ci/linter/run-all.sh
LINT_ONLY="shellcheck ruff" ci/linter/run-all.sh   # only these; --list prints the names
```

Exit codes: `0` clean, `1` findings present, `2` a tool or prerequisite is missing
(`NGINX_SRC_TREE` for clang-tidy) or `LINT_ONLY` names an unknown check.

CI runs the same script with a `LINT_ONLY` each: `security-scanners.yml` for the
four C scanners, `lint.yml` for the rest. `ci/tests/tools/test-run-all.sh` fails when
a check is in neither list.

## Two overlapping local gates

This repo has **two** local lint mechanisms that both exist and both work,
covering overlapping but not identical ground:

- **`ci/linter/run-all.sh`** (this directory) — what CI runs, over the whole tracked
  tree.
- **`.pre-commit-config.yaml`** via `.githooks/pre-commit` — whitespace/EOF
  fixers, `detect-private-key`, `gitleaks`, plus its own flawfinder, semgrep,
  cppcheck and ruff hooks at thresholds mirroring `run-all.sh`'s. Runs on
  staged files only, on every `git commit`.

CI does not run `pre-commit`. Running both locally means running flawfinder, semgrep,
cppcheck and ruff twice.

## Extending

- New shell/C/Python file type already covered by an existing checker: no
  change needed, `run-all.sh`'s file-selection globs pick it up automatically.
- New workflow: add a row to the table in `.github/CI.md` in the same commit, or
  `lint-docs-drift.sh` fails the build.
- New checker: follow the "Extend" note in the header of `run-all.sh`, and add its
  install step to `install.sh`.
