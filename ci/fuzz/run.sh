#!/usr/bin/env bash
# Copyright (C) 2026 Thijs Eilander
# SPDX-License-Identifier: BSD-2-Clause
#
# ci/fuzz/run.sh -- replay what is known, then look for something new.
#
#   ci/fuzz/run.sh [SECONDS]    0 (default) replays only; more also fuzzes every
#                               target that long, all of them at the same time
#
# Replay runs the whole committed corpus once, so a crash that comes back fails in
# seconds. There is one target per corpus_KIND directory: fuzz_strip_KIND, made by
# build.sh. A new crash is left here as crash-KIND-*: commit it with the fix as
# corpus_KIND/regress-<what>. New corpus units go to corpus_KIND-min/.
#
# Exit: 0 clean, 1 a target crashed, 2 nothing to run or bad usage.
set -uo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")" || exit 2
secs="${1:-0}"
[[ "$secs" =~ ^[0-9]{1,5}$ ]] || { echo "usage: run.sh [SECONDS, at most 99999]" >&2; exit 2; }

shopt -s nullglob
targets=()
for dir in corpus_*/; do
    k="${dir#corpus_}" k="${k%/}"
    case "$k" in *-min) continue ;; esac
    [ -x "fuzz_strip_$k" ] || { echo "fuzz_strip_$k is not built, run ci/fuzz/build.sh" >&2; exit 2; }
    seeds=("$dir"*)
    [ "${#seeds[@]}" -gt 0 ] || { echo "$dir has no seeds" >&2; exit 2; }
    targets+=("$k")
done
[ "${#targets[@]}" -gt 0 ] || { echo "no fuzz targets in $PWD" >&2; exit 2; }

logs="$(mktemp -d)" || exit 2
trap 'rm -rf "${logs:?}"' EXIT
dict=()
dict_of() {
    dict=()
    [ ! -f "fuzz.dict.$1" ] || dict=(-dict="fuzz.dict.$1")
}

replay() {
    dict_of "$1"
    "./fuzz_strip_$1" -runs=0 "${dict[@]}" -artifact_prefix="crash-$1-" "corpus_$1"
}

discover() {
    local t="./fuzz_strip_$1"
    dict_of "$1"
    # New units go to the first directory, so the committed corpus stays as it is.
    mkdir -p "work/$1" "corpus_$1-min"
    "$t" -max_total_time="$secs" "${dict[@]}" -print_final_stats=1 \
        -artifact_prefix="crash-$1-" "work/$1" "corpus_$1" || return 1
    # A merge skips an input that crashes and still exits 0, so look for a new file.
    : >"$logs/$1.start"
    "$t" -merge=1 -artifact_prefix="crash-$1-merge-" "corpus_$1-min" "corpus_$1" "work/$1" || return 1
    ! find . -maxdepth 1 -name "crash-$1-merge-*" -newer "$logs/$1.start" | grep .
}

# all <replay|discover> <text>: every target at the same time; 1 if one failed.
all() {
    local i k pids=() rc=0
    for k in "${targets[@]}"; do
        "$1" "$k" >"$logs/$k" 2>&1 &
        pids+=("$!")
    done
    for i in "${!targets[@]}"; do
        k="${targets[$i]}"
        if wait "${pids[$i]}"; then
            echo "ok   $k: $2"
            grep -E '^stat::|^Done|^INFO: seed corpus' "$logs/$k" | sed 's/^/     /'
        else
            echo "FAIL $k: $2"
            tail -n 200 "$logs/$k" | sed 's/^/     | /'
            rc=1
        fi
    done
    return "$rc"
}

# All replays first: a known crash is reported now, not after an hour of fuzzing.
all replay "corpus" || exit 1
[ "$secs" -eq 0 ] || all discover "${secs}s of fuzzing" || exit 1
