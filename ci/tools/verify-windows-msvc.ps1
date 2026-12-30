# Copyright (C) 2026 Thijs Eilander
# SPDX-License-Identifier: BSD-2-Clause
#
# ci/tools/verify-windows-msvc.ps1 -- check the static MSVC build in the current
# directory, an nginx source tree: the module is registered, a good directive is
# accepted, an unknown one refused, and a live response is minified.
#
# Env: TEST_BASE_PORT. Fails with an exception. windows-build.yml calls it.
$ErrorActionPreference = 'Stop'
if (-not (Test-Path objs\nginx.exe)) { throw 'nginx.exe missing' }
if (-not (Test-Path objs\addon\src\ngx_http_strip_filter_module.obj)) {
  throw 'module object missing'
}
if (-not (Test-Path objs\addon\src\strip_core_nginx_win32.obj)) {
  throw 'core object missing'
}
if ((Get-Content objs\ngx_modules.c -Raw) -notmatch
    'ngx_http_strip_filter_module') {
  throw 'module absent from static module table'
}
New-Item -ItemType Directory -Force `
  -Path conf, logs, temp, html\raw, html\min | Out-Null
$fixture = '<html><!--drop--><button disabled="disabled">x</button></html>'
$fixture | Set-Content -Encoding ascii html\raw\item.html
$fixture | Set-Content -Encoding ascii html\min\item.html
function Write-Conf([string]$directive) {
  @('events { worker_connections 64; }', 'http {', ' server {',
    "  listen 127.0.0.1:$env:TEST_BASE_PORT;", '  location / {',
    '   root html;', '   default_type application/json;',
    "   $directive", '  }', ' }', '}') |
    Set-Content -Encoding ascii conf/nginx.conf
}
function Test-Config {
  $old = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  try {
    & .\objs\nginx.exe -p . -c conf/nginx.conf -t 2>&1 |
      Out-String | Write-Host
    return $LASTEXITCODE
  } finally { $ErrorActionPreference = $old }
}
Write-Conf 'strip_json on;'
if ((Test-Config) -ne 0) { throw 'valid strip_json directive rejected' }
Write-Conf 'strip_NOT_A_DIRECTIVE on;'
if ((Test-Config) -eq 0) { throw 'bogus directive accepted' }
@('events { worker_connections 64; }', 'http {', ' server {',
  "  listen 127.0.0.1:$env:TEST_BASE_PORT;",
  '  location /raw/ { root html; }',
  '  location /min/ { root html; strip on; }',
  ' }', '}') | Set-Content -Encoding ascii conf/nginx.conf
$nginx = Start-Process -FilePath .\objs\nginx.exe `
  -ArgumentList '-p', '.', '-c', 'conf/nginx.conf' -PassThru
try {
  $client = [System.Net.Http.HttpClient]::new()
  $raw = $null
  foreach ($attempt in 1..30) {
    try {
      $response = $client.GetAsync(
        "http://127.0.0.1:$env:TEST_BASE_PORT/raw/item.html").Result
      if ([int]$response.StatusCode -eq 200) {
        $raw = $response.Content.ReadAsStringAsync().Result
        break
      }
    } catch {}
    Start-Sleep -Milliseconds 200
  }
  if ($null -eq $raw) { throw 'nginx did not become ready' }
  $min = $client.GetStringAsync(
    "http://127.0.0.1:$env:TEST_BASE_PORT/min/item.html").Result
  if ($raw -notmatch '<!--drop-->' -or
      $min.TrimEnd() -ne '<html><button disabled>x</button></html>') {
    throw 'conservative HTML transform mismatch'
  }
  if ($min.Length -ge $raw.Length) {
    throw "filtered response was not smaller: raw=$($raw.Length) min=$($min.Length)"
  }
} finally {
  & .\objs\nginx.exe -p . -c conf/nginx.conf -s stop
  $nginx.WaitForExit(5000) | Out-Null
}
