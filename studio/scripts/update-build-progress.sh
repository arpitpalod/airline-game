#!/usr/bin/env bash
set -euo pipefail

: "${GH_TOKEN:?GitHub token is required}"
: "${GH_REPOSITORY:?Repository is required}"
: "${CARD_NUMBER:?Build card number is required}"

PHASE="${1:-Build in progress}"
DETAIL="${2:-The build is running.}"
RUN_URL="${GITHUB_SERVER_URL:-https://github.com}/${GH_REPOSITORY}/actions/runs/${GITHUB_RUN_ID:-}"
UPDATED_AT="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
PAYLOAD="$(jq -cn --arg phase "$PHASE" --arg detail "$DETAIL" --arg run_url "$RUN_URL" --arg updated_at "$UPDATED_AT" '{phase:$phase,detail:$detail,run_url:$run_url,updated_at:$updated_at}')"
BODY="$(jq -rn --arg phase "$PHASE" --arg detail "$DETAIL" --arg run_url "$RUN_URL" --arg payload "$PAYLOAD" '"**Build progress · \\($phase)**\\n\\n\\($detail)\\n\\n[View GitHub Actions run](\\($run_url))\\n\\n<!-- studio-build-progress:\\($payload) -->"')"

COMMENTS="$(gh api "repos/$GH_REPOSITORY/issues/$CARD_NUMBER/comments?per_page=100")"
COMMENT_ID="$(printf '%s' "$COMMENTS" | jq -r '[.[] | select(.body | contains("<!-- studio-build-progress:"))] | last | .id // empty')"

if [ -n "$COMMENT_ID" ]; then
  gh api --method PATCH "repos/$GH_REPOSITORY/issues/comments/$COMMENT_ID" -f body="$BODY" >/dev/null
else
  gh api --method POST "repos/$GH_REPOSITORY/issues/$CARD_NUMBER/comments" -f body="$BODY" >/dev/null
fi
