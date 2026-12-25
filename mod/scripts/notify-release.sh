#!/usr/bin/env bash
# Explicitly dispatch the release-notification workflow for a given tag.
# Usage: notify-release.sh <tag>
set -uo pipefail

TAG="${1:-}"
if [[ -z "${GH_TOKEN:-}" ]]; then
  echo "GH_TOKEN not set; skip notify"
  exit 0
fi

API="https://api.github.com/repos/${GITHUB_REPOSITORY}/actions/workflows/notify-release.yml/dispatches"
BODY="$(jq -n --arg tag "$TAG" '{ref: "main", inputs: {tag: $tag}}')"
echo "dispatching notify for tag: ${TAG:-<latest>}"

CODE="$(curl -s -o /tmp/notify_dispatch_resp.txt -w '%{http_code}' \
  -X POST \
  -H "Authorization: Bearer ${GH_TOKEN}" \
  -H "Accept: application/vnd.github+json" \
  -H "Content-Type: application/json" \
  -d "$BODY" \
  "$API")"

echo "dispatch http=$CODE"
if [[ -s /tmp/notify_dispatch_resp.txt ]]; then cat /tmp/notify_dispatch_resp.txt; fi
if [[ "$CODE" != "204" ]]; then
  echo "::warning::notify dispatch failed (http $CODE)"
fi
