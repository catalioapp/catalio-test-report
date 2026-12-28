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
  echo 202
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
    ACTIONS_ID_TOKEN_REQUEST_TOKEN=runner-secret "$@" bash "$script" > output 2>&1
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
