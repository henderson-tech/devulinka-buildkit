#!/usr/bin/env bash
# image-login.sh: the body of actions/image-login (its action.yml says what it
# does). BK_REGISTRY, BK_USER and BK_TOKEN come from the action. No secret ever
# goes on a command line, where every process of the job could read it.
set -euo pipefail

die() { echo "::error::$*"; exit 1; }

[[ ${BK_REGISTRY:-} =~ ^[a-z0-9.-]+(:[0-9]+)?$ ]] || die "registry '${BK_REGISTRY:-}' is not a host name with an optional port"

if [[ $BK_REGISTRY == ghcr.io ]]; then
  docker login ghcr.io --username "$BK_USER" --password-stdin <<<"$BK_TOKEN"
  { echo 'cache='; echo 'cache-trusted='; } >>"$GITHUB_OUTPUT"
  exit 0
fi

[[ -n ${ACTIONS_ID_TOKEN_REQUEST_URL:-} && -n ${ACTIONS_ID_TOKEN_REQUEST_TOKEN:-} ]] ||
  die "$BK_REGISTRY needs GitHub's OIDC token: give this job 'permissions: id-token: write'"

url="https://$BK_REGISTRY" sep='?'
[[ $ACTIONS_ID_TOKEN_REQUEST_URL != *\?* ]] || sep='&'
jwt=$(curl -fsS --retry 4 --retry-all-errors --max-time 20 \
  -H @- "$ACTIONS_ID_TOKEN_REQUEST_URL${sep}audience=$(jq -rn --arg u "$url" '$u | @uri')" \
  <<<"Authorization: bearer $ACTIONS_ID_TOKEN_REQUEST_TOKEN" | jq -er .value) ||
  die 'GitHub gave this job no OIDC token'
echo "::add-mask::$jwt"

# A refusal is final and says why; only a registry that does not answer is
# asked again.
answer=$(curl -sS --retry 4 --retry-connrefused --max-time 30 -X POST -H @- \
  -w '\n%{http_code}' "$url/-/spajz/images/v1/ci-login" <<<"Authorization: Bearer $jwt") ||
  die "$BK_REGISTRY did not answer"
code=${answer##*$'\n'} body=${answer%$'\n'*}
[[ $code == 200 ]] ||
  die "$BK_REGISTRY refused this job ($code): $(jq -r '.errors[0].message // "no reason given"' <<<"$body" 2>/dev/null || echo 'no reason given')"

password=$(jq -er .password <<<"$body") || die "$BK_REGISTRY answered without a login"
echo "::add-mask::$password"
docker login "$BK_REGISTRY" --username "$(jq -er .username <<<"$body")" --password-stdin <<<"$password"

{
  echo "cache=$BK_REGISTRY/$(jq -er '.cache_write[0]' <<<"$body")"
  echo "cache-trusted=$BK_REGISTRY/$(jq -er '.cache_read[0]' <<<"$body")"
} >>"$GITHUB_OUTPUT"
