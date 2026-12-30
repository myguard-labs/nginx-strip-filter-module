# Contributing

Thank you for contributing — genuinely. Small modules like this live or die
on people who show up with a patch, a bug report, or an awkward question.
You are welcome here.

That said: this document is not decoration. Every rule below exists because
someone (usually us) broke something in a way that took a weekend to clean
up. Read it once before your first PR and you will save us both a round
trip. Break the rules and CI will catch you anyway — the robots are
patient, but they do not negotiate.

If anything here is unclear, **ask**. Asking early is a sign you're doing it
right, not that you're slow. Open an issue, open a draft PR, or mail
**github@myguard.nl**. We answer, and we mentor — everyone who works on
this code started by not knowing nginx internals either.

## TL;DR checklist

- [ ] One feature or fix per PR — no stacked PRs, no drive-by refactors.
- [ ] Code follows nginx style and matches the code around it.
- [ ] Every new feature or bugfix ships a test in the same PR.
- [ ] README updated in the same PR if behaviour changed.
- [ ] All CI checks green. No skipping, no "it works on my machine".
- [ ] Commit messages: imperative subject, body explains *why*.
      No AI co-author trailers.

## How CI works here

A pull request runs `ci.yml`: quick checks of what you changed, on nginx mainline.
The slow checks run monthly in `ci-deep.yml`; a maintainer can start them on your
branch. The [table in .github/CI.md](.github/CI.md) says what runs where. In short:

- **Lint** — the `ci/linter/run-all.sh` checks of scripts and workflows. Run it before
  you push and this one is green on arrival.
- **Build & Test** — runs the unit tests (`ci/tests/unit/`, no nginx), builds the
  module, checks that it loads and refuses a bad config, then runs Test::Nginx
  (`ci/t/`) and the runtime suite (`ci/tools/test_runtime.py`: chunk seams,
  concurrency, reload under load).
- **Security scanners** — static analysis of `src/`: it reads the code without
  running it and flags dangerous patterns.
- **A/UBSan** — Test::Nginx on a server built with AddressSanitizer and
  UndefinedBehaviorSanitizer. They make memory bugs crash loudly at the exact line.
  If ASan complains, the bug is real — fix it, don't suppress it.
- **Fuzz replay** — feeds the committed corpus to the six parsers.

CI Deep adds nginx stable and Angie, an hour of fuzzing per target, Memcheck and
Helgrind, CodeQL, the two Windows builds and a coverage report.

Your PR merges when **all** checks are green. If a gate fails and you
believe the gate is wrong, say so in the PR — with evidence, not vibes.

Before pushing a parser or fuzz-harness change, fuzz locally first:
`ci/fuzz/build.sh` compiles the six targets, and `ci/fuzz/run.sh 60` replays the
corpus and fuzzes each of them for a minute.

## Local checks before you push

This repo tracks a pre-commit hook at `.githooks/pre-commit`. Git does **not**
run it until you point `core.hooksPath` at that directory — do this once per
clone:

```bash
git config core.hooksPath .githooks
```

Verify it took:

```bash
git config --get core.hooksPath     # -> .githooks
```

Once enabled, every `git commit` runs the `pre-commit` framework
(`.pre-commit-config.yaml`) against your staged files — whitespace/EOF
fixers, `detect-private-key`, `gitleaks`, flawfinder, semgrep, cppcheck and
ruff at the same thresholds CI gates on. It needs `pre-commit >= 4.6.1` on
`PATH` (`pipx install pre-commit`); the hook fails loudly, never silently, if
that binary is missing. Bypass in an emergency with `git commit --no-verify`
— CI still gates the PR either way.

Separately, `ci/linter/run-all.sh` is what CI runs. It covers overlapping but not
identical ground (adds shellcheck, actionlint, `lint-ci-ports.sh`,
`lint-docs-drift.sh`; runs over the whole tree, not just staged files) and is not
wired into the hook. Install its tools with `ci/linter/install.sh`. Full detail on both
gates: [ci/linter/README.md](ci/linter/README.md).

## Coding conventions

- **nginx style.** This is an nginx module: follow the
  [nginx style guide](https://nginx.org/en/docs/dev/development_guide.html#code_style)
  — 4-space indents, `ngx_` types (`ngx_int_t`, `ngx_str_t`, …), K&R-ish
  bracing as used by nginx core, `/* comments */`.
- **Match the surrounding code.** When in doubt, the file you are editing
  is the style guide. A patch that reads like the code around it is a
  patch we can review quickly.
- **Memory comes from pools.** Allocate from the request/config pool
  (`ngx_palloc`) unless you have a documented reason not to. If you
  `malloc`, you own the cleanup handler.
- **Handle every error path.** nginx runs for months; "can't happen"
  happens. Check return values, log with `ngx_log_error`, fail closed.
- **Comments explain *why*, not *what*.** A surprising nginx-internals
  fact, a footgun, a rejected alternative — write it down at the call
  site or in the README. No undocumented behaviour ships.

## Tests

Every function and every feature gets a test **in the same PR** that adds
it. Not a follow-up PR. Not "later". Same PR.

- New parser or handler → a unit or runtime test exercising it, including
  the ugly inputs (empty, oversized, malformed, truncated).
- Bug fix → a regression test that **fails before the fix and passes
  after**. That's the proof the test actually tests something.
- New input parser → a libFuzzer target in `ci/fuzz/`.

Where tests live varies slightly per module (unit suites under `ci/tests/unit/`, `ci/t/*.t`
Test::Nginx files, runtime suites under `ci/tools/`) — look at the existing
tests in this repo and put yours next to them. A PR that adds code without
a test will not be merged, and yes, we check.

## Pull requests

- **One feature or issue per PR.** The title says what it does. If a PR
  grows a second concern, split it.
- **No stacked PRs.** Every PR branches from and targets the default
  branch independently. Stacks fall over the moment PR #1 gets review
  changes, and untangling them costs more than the stacking saved.
- **Open an issue first** for anything non-trivial; the PR references it
  (`Closes #N`).
- **Keep it reviewable in one sitting.** Small PRs merge fast; 2000-line
  PRs grow moss while we find an afternoon to do them justice.
- **Update the README in the same PR** when behaviour, directives, or
  defaults change. The README must never lag the default branch.
- The default branch is protected by convention: changes land via PR with
  green CI, not direct push.

## Commits

- Imperative subject line ("add X", "fix Y"), ≤ 72 chars.
- Body explains *why* — the design choice made and what was rejected.
- No AI co-author trailers. None.

## Ask for help

Stuck on nginx internals? Not sure where a test belongs? Fuzzer output
looks like hieroglyphics? Ask. Open a draft PR with what you have and say
what you're unsure about — a draft PR full of questions is a perfectly
good contribution. We would much rather spend ten minutes pointing you in
the right direction than review a week of effort aimed at the wrong wall.

## Contact

Questions, security reports, or anything that doesn't fit an issue:
**github@myguard.nl**
