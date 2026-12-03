#!/usr/bin/env bash
# Delete a stale GitHub release and tag before publishing a new one.
# Usage: drop-stale-release.sh <tag>
set -uo pipefail

TAG="${1:-}"
if [[ -z "$TAG" ]]; then
  echo "usage: $0 <tag>"
  exit 2
fi
if [[ -z "${GH_TOKEN:-}" ]]; then
  echo "GH_TOKEN not set"
  exit 2
fi

API="https://api.github.com/repos/${GITHUB_REPOSITORY}"
AUTH="Authorization: Bearer ${GH_TOKEN}"
ACC="Accept: application/vnd.github+json"

echo "checking stale release/tag: $TAG"

RID="$(curl -s -H "$AUTH" -H "$ACC" "${API}/releases/tags/${TAG}" | jq -r '.id // empty')"
if [[ -n "$RID" ]]; then
  echo "deleting stale release id=$RID"
  curl -s -X DELETE -H "$AUTH" -H "$ACC" "${API}/releases/${RID}"
else
  echo "no stale release"
fi

CODE="$(curl -s -o /dev/null -w '%{http_code}' -H "$AUTH" "${API}/git/ref/tags/${TAG}")"
if [[ "$CODE" == "200" ]]; then
  echo "deleting stale tag ref: $TAG"
  curl -s -X DELETE -H "$AUTH" -H "$ACC" "${API}/git/refs/tags/${TAG}"
else
  echo "no stale tag (http $CODE)"
fi

echo "done"
