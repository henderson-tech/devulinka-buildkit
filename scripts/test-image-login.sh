#!/usr/bin/env bash
# Tests scripts/image-login.sh with a fake curl and docker: which door each
# registry takes, what a refusal looks like, and that no secret reaches a
# command line.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
mkdir "$T/bin"
fail() { echo "FAIL: $*" >&2; cat "$T/out" "$T/calls" >&2 || true; exit 1; }

cat >"$T/bin/curl" <<'FAKE'
#!/usr/bin/env bash
echo "curl $*" >>"$T/calls"
head=$(cat); echo "curl stdin: $head" >>"$T/stdin"
case "$*" in
  *ci-login*)
    [ "$head" = "Authorization: Bearer the-jwt" ] || exit 9
    printf '%s\n%s' "$FAKE_BODY" "$FAKE_CODE" ;;
  *audience=*) [ -z "${FAKE_NO_JWT:-}" ] || exit 22; echo '{"value":"the-jwt"}' ;;
esac
FAKE
cat >"$T/bin/docker" <<'FAKE'
#!/usr/bin/env bash
echo "docker $* < $(cat)" >>"$T/docker"
FAKE
chmod +x "$T/bin/"*

run() { # VAR=… pairs for the script
  : >"$T/calls"; : >"$T/stdin"; : >"$T/docker"; : >"$T/gh"
  rc=0
  env T="$T" PATH="$T/bin:$PATH" GITHUB_OUTPUT="$T/gh" BK_USER=me BK_TOKEN=gh-token "$@" \
    bash "$here/image-login.sh" >"$T/out" 2>&1 || rc=$?
}
oidc=(ACTIONS_ID_TOKEN_REQUEST_URL='https://gh.test/t?a=1' ACTIONS_ID_TOKEN_REQUEST_TOKEN=req-token)
good='{"username":"ci","password":"pass-word","cache_read":["cache/o/r/trusted/","cache/o/r/pr-5/"],"cache_write":["cache/o/r/pr-5/"]}'

run BK_REGISTRY=ghcr.io
[[ $rc == 0 && $(cat "$T/docker") == "docker login ghcr.io --username me --password-stdin < gh-token" ]] || fail 'ghcr.io'
[[ ! -s $T/calls && $(cat "$T/gh") == $'cache=\ncache-trusted=' ]] || fail 'ghcr.io asks nobody and has no cache of ours'

run BK_REGISTRY=reg.test:5000 "${oidc[@]}" FAKE_CODE=200 FAKE_BODY="$good"
[[ $rc == 0 && $(cat "$T/docker") == "docker login reg.test:5000 --username ci --password-stdin < pass-word" ]] || fail 'our registry'
grep -q 'audience=https%3A%2F%2Freg.test%3A5000' "$T/calls" || fail 'the audience is the registry'
[[ $(cat "$T/gh") == $'cache=reg.test:5000/cache/o/r/pr-5/\ncache-trusted=reg.test:5000/cache/o/r/trusted/' ]] || fail 'the cache outputs'
grep -q '::add-mask::pass-word' "$T/out" && grep -q '::add-mask::the-jwt' "$T/out" || fail 'both secrets are masked'
grep -qE 'req-token|the-jwt|pass-word' "$T/calls" && fail 'a secret on a command line'

run BK_REGISTRY=reg.test:5000 ACTIONS_ID_TOKEN_REQUEST_URL='https://gh.test/t' ACTIONS_ID_TOKEN_REQUEST_TOKEN=req-token FAKE_CODE=200 FAKE_BODY="$good"
grep -q 'https://gh.test/t?audience=' "$T/calls" || fail 'a request URL without a query'

run BK_REGISTRY=reg.test:5000
[[ $rc == 1 ]] && grep -q 'id-token: write' "$T/out" || fail 'the missing permission is named'
run BK_REGISTRY=reg.test:5000 "${oidc[@]}" FAKE_NO_JWT=1
[[ $rc == 1 ]] && grep -q 'no OIDC token' "$T/out" || fail 'no token from GitHub'
run BK_REGISTRY=reg.test:5000 "${oidc[@]}" FAKE_CODE=403 FAKE_BODY='{"errors":[{"message":"o/r has no rule"}]}'
[[ $rc == 1 && ! -s $T/docker ]] && grep -q 'refused this job (403): o/r has no rule' "$T/out" || fail 'a refusal says why'
run BK_REGISTRY=reg.test:5000 "${oidc[@]}" FAKE_CODE=502 FAKE_BODY='<html>'
[[ $rc == 1 ]] && grep -q 'no reason given' "$T/out" || fail 'an answer that is no JSON'
run BK_REGISTRY='evil.test/x?' "${oidc[@]}"
[[ $rc == 1 && ! -s $T/calls ]] || fail 'a registry that is no host'
echo 'image-login: ok'
