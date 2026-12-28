#!/usr/bin/env bash
# Exercise the composite action without live credentials or network access.
set -euo pipefail
script="$(cd "$(dirname "$0")/.." && pwd)/post.sh"
dir="$(mktemp -d)"
trap 'rm -rf "$dir"' EXIT
cd "$dir"
echo '<testsuites/>' > junit.xml
cat > curl <<'FAKE'
#!/usr/bin/env bash
set -eu
echo "$*" >> calls
while [[ $# -gt 0 ]]; do
  case "$1" in
    -o) shift; out="$1" ;;
    -H) shift; [[ "$1" != @* ]] || cat "${1#@}" >> headers ;;
    -G) mode=github ;;
    -X) mode=post ;;
  esac
  shift
done
if [[ "$mode" == github ]]; then
  echo '{"value":"fake.id.token"}' > "$out"
  echo "${STATUS:-200}"
elif [[ "$out" == /dev/null ]]; then
  echo "${UPLOAD_STATUS:-202}"
else
  echo '{"access_token":"legacy"}' > "$out"
  echo 200
fi
FAKE
chmod +x curl
report() {
  : > calls
  : > headers
  env -i PATH="$dir:$PATH" ACTIONS_ID_TOKEN_REQUEST_URL='https://example.invalid/token?x=1' \
    ACTIONS_ID_TOKEN_REQUEST_TOKEN=runner-secret "$@" bash "$script" > output 2>&1 || return $?
  ! grep -Eq 'runner-secret|fake.id.token' calls output || exit 1
}
report
grep -q 'audience=https://catalio.ai/ci' calls
grep -q 'https://catalio.ai/api/v1/test-runs' calls
[[ "$(cat headers)" == $'Authorization: Bearer runner-secret\nAuthorization: Bearer fake.id.token' ]]
[[ "$(wc -l < calls)" == 2 ]]
report STATUS=403
[[ "$(wc -l < calls)" == 1 ]]
report CATALIO_CLIENT_ID=partial
[[ ! -s calls ]]
report CATALIO_API_BASE_URL=https://example.invalid
[[ ! -s calls ]]
report CATALIO_CLIENT_ID=test CATALIO_CLIENT_SECRET=secret
grep -q '/oauth/token' calls
[[ "$(cat headers)" == 'Authorization: Bearer legacy' ]]

printf 'SF:src/main.js\nDA:1,1\nend_of_record\n' > 'test report.info'
ci=(GITHUB_REPOSITORY=example/project GITHUB_RUN_ID=42 GITHUB_SHA=merge
  GITHUB_EVENT_NAME=pull_request CATALIO_COMMIT=head CATALIO_BASE_SHA=base GITHUB_PR_NUMBER=7)
lcov=('CATALIO_LCOV=test report.info' CATALIO_FLAGS=$'unit\napi')
report "${ci[@]}" "${lcov[@]}" CATALIO_MODE=both
[[ "$(wc -l < calls)" == 4 ]]
[[ "$(grep -c 'Bearer fake.id.token' headers)" == 3 ]]
grep -q 'code-coverage.*commit_sha=head.*run=42.*pr_number=7.*event=pull_request.*base_sha=base.*part=unit.*parts=2' calls
grep -q 'part=api' calls
grep -q 'test-runs.*commit_sha=head' calls
report "${ci[@]}" CATALIO_MODE=coverage CATALIO_CARRY=true
[[ "$(wc -l < calls)" == 2 ]]
grep -q 'code-coverage.*carry=true' calls
report "${ci[@]}" "${lcov[@]}" CATALIO_MODE=coverage CATALIO_PARTS=5
[[ "$(grep -c 'parts=5' calls)" == 2 ]]
[[ "$(wc -l < calls)" == 3 ]]
for invalid in STATUS=403 UPLOAD_STATUS=401 CATALIO_FLAGS= CATALIO_PARTS=1 CATALIO_LCOV=junit.xml CATALIO_CARRY=true CATALIO_MODE=typo; do
  if report "${ci[@]}" "${lcov[@]}" CATALIO_MODE=both "$invalid"; then
    exit 1
  fi
  ! grep -Eq 'oauth/token|test-runs|runner-secret|fake.id.token' calls output || exit 1
done
if report "${ci[@]}" CATALIO_MODE=coverage CATALIO_CARRY=true CATALIO_BASE_SHA=0000; then
  exit 1
fi
