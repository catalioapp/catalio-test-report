#!/usr/bin/env bash
# Called by post.sh with the same authorization header used for JUnit.
set -euo pipefail
fail() {
  echo "Catalio coverage: $1" >&2
  exit 1
}

header="$1"
url="${CATALIO_API_BASE_URL:-https://catalio.ai}"
base="${CATALIO_BASE_SHA:-}"
[[ -n "$2" ]] || fail "Missing commit SHA"
common=(--form-string "repo=${GITHUB_REPOSITORY:?}" --form-string "commit_sha=$2"
  --form-string "run=${GITHUB_RUN_ID:?}")
[[ -z "$3" ]] || common+=(--form-string "branch=$3")
[[ -z "$4" ]] || common+=(--form-string "pr_number=$4")
case "${GITHUB_EVENT_NAME:-}" in
  pull_request | merge_group) common+=(--form-string "event=$GITHUB_EVENT_NAME") ;;
esac
[[ ! "$base" =~ ^0+$ ]] || base=""
[[ -z "$base" ]] || common+=(--form-string "base_sha=$base")

upload() {
  local status
  status="$(curl -sS --connect-timeout 10 --max-time 60 --retry 3 --retry-max-time 180 \
    -o /dev/null -w '%{http_code}' -X POST "${url%/}/api/v1/code-coverage" \
    -H "@$header" "${common[@]}" "$@")" || fail "Request failed"
  [[ "$status" =~ ^2[0-9][0-9]$ ]] || fail "Upload rejected (HTTP $status)"
  echo "Catalio coverage accepted (HTTP $status)"
}

file="${CATALIO_LCOV:-}"
case "${CATALIO_CARRY:-false}" in
  true)
    [[ -n "$base" ]] || fail "Carry requires a base commit"
    [[ -z "$file${CATALIO_FLAGS:-}${CATALIO_PARTS:-}" ]] || fail "Carry cannot include report, flags or parts"
    upload --form-string "carry=true"
    exit 0
    ;;
  false) ;;
  *) fail "carry must be true or false" ;;
esac

[[ -f "$file" ]] && grep -q '^SF:.' -- "$file" || fail "Expected an LCOV report with source records"
names="${CATALIO_FLAGS:-}"
read -r -a flags <<< "${names//$'\n'/ }"
[[ ${#flags[@]} -gt 0 ]] || fail "Specify at least one coverage flag"
parts="${CATALIO_PARTS:-${#flags[@]}}"
[[ "$parts" =~ ^[1-9][0-9]*$ ]] && ((parts >= ${#flags[@]})) || fail "Invalid coverage part count"
declare -A seen=()
for flag in "${flags[@]}"; do
  [[ -z "${seen[$flag]:-}" ]] || fail "Duplicate coverage flag"
  seen["$flag"]=1
done
for flag in "${flags[@]}"; do
  upload --form-string "part=$flag" --form-string "parts=$parts" \
    -F 'report=@-;filename=lcov.info;type=text/plain' < "$file"
done
