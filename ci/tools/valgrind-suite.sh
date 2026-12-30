#!/usr/bin/env bash
# Copyright (C) 2026 Thijs Eilander
# SPDX-License-Identifier: BSD-2-Clause
#
# ci/tools/valgrind-suite.sh -- the Test::Nginx suite with nginx under Valgrind.
#
#   ci/tools/valgrind-suite.sh memcheck|helgrind BUILD_TREE [TEST...]
#
# BUILD_TREE is a ci-build.sh debug tree. TEST defaults to ci/t/. TEST_BASE_PORT
# sets the port. The reports are left in valgrind-logs/.
#
# The verdict comes from the reports: Test::Nginx ignores the exit status of the
# server, so --error-exitcode alone would change nothing.
#
# Exit: 0 clean, 1 a test failed, Valgrind found an error or a report is missing,
# 2 bad usage.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
tool="${1:-}"
# Without the debug info of the closed .so its frames would read `???`.
opts=(--tool="$tool" --error-exitcode=99 --keep-debuginfo=yes
      --suppressions="$root/ci/tools/valgrind.supp")
case "$tool" in
    memcheck)
        opts+=(--track-origins=yes --leak-check=full --show-leak-kinds="definite,indirect"
               --errors-for-leak-kinds="definite,indirect") ;;
    helgrind) ;;
    *) echo "usage: valgrind-suite.sh memcheck|helgrind BUILD_TREE [TEST...]" >&2; exit 2 ;;
esac
build="$(cd "${2:?missing BUILD_TREE}" && pwd)" || exit 2
shift 2
cd "$root"
[ "$#" -gt 0 ] || set -- ci/t/

logs="$root/valgrind-logs"
rm -rf "${logs:?}"
mkdir "$logs"

# Test::Nginx prepends `valgrind -q`, and -q leaves out the ERROR SUMMARY that is
# read below. The -v takes that back: do not remove it.
export TEST_NGINX_USE_VALGRIND="-v ${opts[*]} --log-file=$logs/%p.log"
# TEST_NGINX_BINARY must be the bare server: a command with arguments is refused.
export TEST_NGINX_BINARY="$build/objs/nginx"
export TEST_NGINX_LOAD_MODULES="$build/objs/ngx_http_strip_filter_module.so"
export TEST_NGINX_SERVROOT="$root/ci/t/servroot"
export TEST_NGINX_PORT="${TEST_BASE_PORT:-18880}"
export TEST_NGINX_SLEEP=2

rc=0
PATH="$build/objs:$PATH" prove -v "$@" || rc=1

shopt -s nullglob
reports=("$logs"/*.log)
[ "${#reports[@]}" -gt 0 ] || { echo "FAIL: no Valgrind report, nothing was checked" >&2; exit 1; }
bad=0
for report in "${reports[@]}"; do
    if ! grep -q 'ERROR SUMMARY: 0 errors' "$report"; then
        bad=$((bad + 1))
        echo "FAIL: $report" >&2
        grep -vE '^(--|==[0-9]+== *$)' "$report" | head -n 60 >&2 || true
    fi
done
echo "$tool: ${#reports[@]} reports, $bad with errors or without a summary"
[ "$bad" -eq 0 ] || rc=1
exit "$rc"
