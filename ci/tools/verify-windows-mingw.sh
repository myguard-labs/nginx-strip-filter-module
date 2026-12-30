#!/usr/bin/env bash
# Copyright (C) 2026 Thijs Eilander
# SPDX-License-Identifier: BSD-2-Clause
#
# ci/tools/verify-windows-mingw.sh -- check the dynamic MinGW build in the current
# directory, an nginx source tree: the module is registered, a good directive is
# accepted, an unknown one refused, and a live response is minified.
#
# Env: TEST_BASE_PORT. Exit: 0 all passed. windows-build.yml calls it in MSYS2.
set -euo pipefail
test -f objs/nginx.exe
test -f objs/ngx_http_strip_filter_module.so
test -f objs/addon/src/ngx_http_strip_filter_module.o
test -f objs/addon/src/strip_core_nginx_win32.o
grep -q ngx_http_strip_filter_module \
  objs/ngx_http_strip_filter_module_modules.c
mkdir -p conf logs temp html/raw html/min
fixture='<html><!--drop--><button disabled="disabled">x</button></html>'
printf '%s' "$fixture" > html/raw/item.html
printf '%s' "$fixture" > html/min/item.html
write_conf() {
  printf '%s\n' \
    'load_module objs/ngx_http_strip_filter_module.so;' \
    'events { worker_connections 64; }' \
    "http { server { listen 127.0.0.1:${TEST_BASE_PORT}; location / {" \
    'root html; default_type application/json;' \
    "$1" \
    '} } }' > conf/nginx.conf
}
write_conf 'strip_json on;'
./objs/nginx.exe -p . -c conf/nginx.conf -t
write_conf 'strip_NOT_A_DIRECTIVE on;'
if ./objs/nginx.exe -p . -c conf/nginx.conf -t 2>&1; then
  echo 'bogus directive accepted'
  exit 1
fi
printf '%s\n' \
  'load_module objs/ngx_http_strip_filter_module.so;' \
  'events { worker_connections 64; }' \
  "http { server { listen 127.0.0.1:${TEST_BASE_PORT};" \
  'location /raw/ { root html; }' \
  'location /min/ { root html; strip on; }' \
  '} }' > conf/nginx.conf
./objs/nginx.exe -p . -c conf/nginx.conf &
nginx_pid=$!
trap './objs/nginx.exe -p . -c conf/nginx.conf -s stop || true; wait "$nginx_pid" || true' EXIT
for _ in $(seq 1 30); do
  raw=$(curl.exe -fsS "http://127.0.0.1:${TEST_BASE_PORT}/raw/item.html" 2>/dev/null || true)
  printf '%s' "$raw" | grep -q '<!--drop-->' && break
  sleep 0.2
done
min=$(curl.exe -fsS "http://127.0.0.1:${TEST_BASE_PORT}/min/item.html")
printf '%s' "$raw" | grep -q '<!--drop-->'
[ "$min" = '<html><button disabled>x</button></html>' ] || {
  echo "conservative HTML transform mismatch: $min"
  exit 1
}
[ "${#min}" -lt "${#raw}" ] || {
  echo "filtered response was not smaller: raw=${#raw} min=${#min}"
  exit 1
}
