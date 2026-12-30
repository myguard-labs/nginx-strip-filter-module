# CI

Two workflows start on their own, plus the weekly version bump. Everything else is
a `workflow_call` file that they use, so no job exists twice.

- **`ci.yml`, on a pull request:** quick checks of what the change touches, on nginx
  mainline. A documentation change runs only the linters.
- **`ci-deep.yml`, monthly and by hand:** everything slow, on every supported server.
  Run it on a branch before a release or a risky merge:
  `gh workflow run ci-deep.yml --ref BRANCH`, with `-f part=valgrind` for one part.

| Workflow | Pull request | CI Deep |
|---|---|---|
| `ci.yml` | starts the checks below | |
| `ci-deep.yml` | | starts the checks below; also a coverage report (never a gate) |
| `lint.yml` | always: scripts, workflows, Python, this table, the flush bound, and the tests of the CI tooling | |
| `build-test.yml` | nginx mainline: unit tests (gcc, clang, ASan and UBSan), build, the module loads, bad config is refused, strict `-Werror` compile, Test::Nginx, runtime suite (chunk seams, concurrency, reload under load) | also nginx stable and Angie |
| `security-scanners.yml` | cppcheck, flawfinder (4 and up), clang-tidy (`cert-*`, `security.*`), semgrep (WARNING and up); all block | the same, with newer rules |
| `asan.yml` | source changes: Test::Nginx under ASan and UBSan | |
| `fuzzing.yml` | source changes: replay the corpus on all six targets, seconds | and an hour of fuzzing per target |
| `valgrind.yml` | | Test::Nginx under Memcheck and under Helgrind |
| `codeql.yml` | | CodeQL, the module's own sources only |
| `windows-build.yml` | | MSVC static and MinGW-w64 dynamic: build, registration, a refused directive, a live response |
| `bump.yml` | | weekly instead: opens a pull request with newer pins |

`ci/tools/ci-changes.sh` decides what a change touches; a path it does not know runs
everything. Require only the check `gate` in branch protection: it is red when a
selected job did not pass or did not run, and its name stays when jobs change.

A failure is a red run, with an artifact where that helps. A failed monthly run is
also reported on Discord.

## Traps

**Valgrind is off pull requests on purpose.** It takes a quarter of an hour per tool.
`asan.yml` covers memory errors there; leaks and uninitialised reads are Memcheck's.

**The verdict of Valgrind comes from its reports, not from the tests.** Test::Nginx
ignores the exit status of the server, and its own `-q` hides the `ERROR SUMMARY`.
`ci/tools/valgrind-suite.sh` takes that back with `-v`.

**Never suppress a Valgrind stack through the module.** `ci/tools/valgrind.supp` is for
nginx's own process-lifetime allocations.

**The ASan server is a static build.** A sanitizer runtime has to be in the
executable: a `.so` in a plain nginx passes every test and checks nothing.

**CodeQL builds in `module` mode without ccache.** It analyses what the build compiles,
so a full build reports on nginx itself, and a ccache hit compiles nothing.

**Every job that binds ports has its own 64 ports** (`TEST_BASE_PORT`): the runners
share a host. `ci/linter/lint-ci-ports.sh` checks that a job declares it.
