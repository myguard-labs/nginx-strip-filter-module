#!/usr/bin/env bash
# Copyright (C) 2026 Thijs Eilander
# SPDX-License-Identifier: BSD-2-Clause
#
# The scripts that give CI Deep its verdict, with stubs for the slow tools:
# valgrind-suite.sh must be red on an error that the tests did not notice and on
# missing reports, check-codeql-db.sh on a source that was not traced, and
# notify-discord.sh must keep the token out of the arguments.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "${work:?}"' EXIT
fail() { echo "FAIL: $1" >&2; exit 1; }

mkdir -p "$work/bin" "$work/ci/tools" "$work/build/objs" "$work/src" "$work/db"
cp "$root"/ci/tools/{valgrind-suite,check-codeql-db,notify-discord}.sh "$work/ci/tools/"
export PATH="$work/bin:$PATH"

# want NAME EXIT COMMAND...
want() {
    local rc=0
    "${@:3}" >"$work/out" 2>&1 || rc=$?
    [ "$rc" -eq "$2" ] || { cat "$work/out" >&2; fail "$1: exit $rc, want $2"; }
}

# prove writes $REPORT to the log file that the Valgrind options name.
cat >"$work/bin/prove" <<'STUB'
#!/usr/bin/env bash
case "$TEST_NGINX_USE_VALGRIND" in "-v "*) ;; *) exit 9 ;; esac
log="${TEST_NGINX_USE_VALGRIND##*--log-file=}"
[ -z "${REPORT:-}" ] || echo "$REPORT" >"${log/\%p/1}"
exit "${PROVE:-0}"
STUB
chmod +x "$work/bin/prove"
suite() { env "$@" "$work/ci/tools/valgrind-suite.sh" memcheck "$work/build"; }
clean='==1== ERROR SUMMARY: 0 errors from 0 contexts (suppressed: 2 from 2)'
want "a clean run" 0 suite REPORT="$clean"
want "an error the tests did not notice" 1 suite REPORT='==1== ERROR SUMMARY: 2 errors from 1 contexts'
want "ten errors" 1 suite REPORT='==1== ERROR SUMMARY: 10 errors from 1 contexts'
want "a report without a summary" 1 suite REPORT='==1== 6,144 bytes in 1 blocks are indirectly lost'
want "no report at all" 1 suite REPORT=
want "a failed test" 1 suite REPORT="$clean" PROVE=1
want "an unknown tool" 2 "$work/ci/tools/valgrind-suite.sh" massif "$work/build"

touch "$work"/src/{core,glue,core_win32}.c
db() { (cd "$work" && python3 -c 'import sys, zipfile
z = zipfile.ZipFile("db/src.zip", "w")
[z.writestr(n, "") for n in sys.argv[1:]]' "$@"); }
db home/r/src/core.c home/r/src/glue.c
want "both sources traced" 0 "$work/ci/tools/check-codeql-db.sh" "$work/db"
db home/r/src/core.c home/r/objs/modules.c
want "one source not traced" 1 "$work/ci/tools/check-codeql-db.sh" "$work/db"
want "no database" 2 "$work/ci/tools/check-codeql-db.sh" "$work/none"

cat >"$work/bin/curl" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >"$CALL.args"
cat >"$CALL.stdin"
exit "${CURL:-0}"
STUB
chmod +x "$work/bin/curl"
export CALL="$work/call" GITHUB_SERVER_URL=https://example.invalid GITHUB_REPOSITORY=o/r GITHUB_RUN_ID=7
notify() { env "$@" "$work/ci/tools/notify-discord.sh" 'CI "Deep" failed'; }
want "no token" 0 notify DISCORD_BOT_TOKEN=
[ ! -e "$CALL.args" ] || fail "no token must not send"
want "a message" 0 notify DISCORD_BOT_TOKEN=t0ken DISCORD_CHANNEL_BUILDS=42
grep -q 't0ken' "$CALL.stdin" || fail "the token must be sent"
! grep -q 't0ken' "$CALL.args" || fail "the token must not be an argument"
grep -qF 'o/r: CI \"Deep\" failed. https://example.invalid/o/r/actions/runs/7' <<<"$(tr -d '\n' <"$CALL.args")" \
    || fail "the message or its link is wrong"
want "a refused message" 22 notify DISCORD_BOT_TOKEN=t0ken DISCORD_CHANNEL_BUILDS=42 CURL=22
echo "verdicts: ok"
