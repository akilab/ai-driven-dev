#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
build_dir=$(mktemp -d)
trap 'rm -rf "$build_dir"' EXIT

dotnet build "$root/app/ProxySearch.csproj" --artifacts-path "$build_dir" --nologo
app="$build_dir/bin/ProxySearch/debug/ProxySearch.dll"
log="$root/data/sample.tsv"

result=$(dotnet "$app" search "$log" 2026-12-01 2026-12-03 PORTAL)
expected=$(printf '2026-12-01\talice\tportal.example\n2026-12-03\talice\tportal.example')
[[ "$result" == "$expected" ]]

result=$(dotnet "$app" search "$log" 2026-12-02 2026-12-02 portal)
[[ -z "$result" ]]

status=0
dotnet "$app" search "$log" 2026-12-03 2026-12-01 portal 2>"$build_dir/error" || status=$?
[[ "$status" == 2 ]]
grep -q '^Usage:' "$build_dir/error"

status=0
dotnet "$app" search "$build_dir/missing.tsv" 2026-12-01 2026-12-03 portal 2>"$build_dir/error" || status=$?
[[ "$status" == 1 ]]
grep -q 'Could not read the log file.' "$build_dir/error"

printf 'PASS: search case and date bounds, empty result, invalid range, missing log\n'
