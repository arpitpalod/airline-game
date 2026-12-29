#!/usr/bin/env bash
set -euo pipefail

: "\${GH_TOKEN:?GitHub token is required}"
: "\${GH_REPOSITORY:?Repository is required}"
: "\${CARD_NUMBER:?Build card number is required}"

PHASE="\${1:-Build in progress}"
DETAIL="\${2:-The build is running.}"
STATE="\${3:-building}"
FALLBACK_ESTIMATE="\${4:-99}"
COLOR="\${5:-green}"
CALIBRATE="\${6:-true}"
SCALE="\${7:-1}"
PRESERVE_START="\${8:-false}"
RUN_URL="\${GITHUB_SERVER_URL:-https://github.com}/\${GH_REPOSITORY}/actions/runs/\${GITHUB_RUN_ID:-}"
UPDATED_AT="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
NOW_EPOCH="$(date -u +%s)"

COMMENTS="$(gh api "repos/$GH_REPOSITORY/issues/$CARD_NUMBER/comments?per_page=100")"
COMMENT_ID="$(printf '%s' "$COMMENTS" | jq -r '[.[] | select(.body | contains("<!-- studio-build-progress:"))] | last | .id // empty')"
PREVIOUS="$(printf '%s' "$COMMENTS" | jq -r '[.[] | select(.body | contains("<!-- studio-build-progress:"))] | last | .body // ""' | grep -oE '<!-- studio-build-progress:\{.*\} -->' | sed 's/^<!-- studio-build-progress://; s/ -->$//' || true)"

ESTIMATE_SECONDS="$FALLBACK_ESTIMATE"
PHASE_STARTED_AT="$UPDATED_AT"
ELAPSED_SECONDS=0
if [ "$PRESERVE_START" = "true" ] && [ -n "$PREVIOUS" ]; then
  PREVIOUS_ESTIMATE="$(printf '%s' "$PREVIOUS" | jq -r '.estimate_seconds // empty')"
  PREVIOUS_START="$(printf '%s' "$PREVIOUS" | jq -r '.phase_started_at // empty')"
  PREVIOUS_ELAPSED="$(printf '%s' "$PREVIOUS" | jq -r '.elapsed_seconds // empty')"
  if [[ "$PREVIOUS_ESTIMATE" =~ ^[0-9]+$ ]] && [ "$PREVIOUS_ESTIMATE" -gt 0 ]; then ESTIMATE_SECONDS="$PREVIOUS_ESTIMATE"; fi
  if [ -n "$PREVIOUS_START" ]; then
    START_EPOCH="$(date -u -d "$PREVIOUS_START" +%s 2>/dev/null || echo "$NOW_EPOCH")"
    if [[ "$PREVIOUS_ELAPSED" =~ ^[0-9]+$ ]] && [ "$PREVIOUS_ELAPSED" -gt 0 ]; then
      ELAPSED_SECONDS="$PREVIOUS_ELAPSED"
    else
      ELAPSED_SECONDS=$((NOW_EPOCH - START_EPOCH))
    fi
    if [ "$ELAPSED_SECONDS" -lt 0 ]; then ELAPSED_SECONDS=0; fi
    if [ "$STATE" = "building" ]; then
      RESUMED_START=$((NOW_EPOCH - ELAPSED_SECONDS))
      PHASE_STARTED_AT="$(date -u -d "@$RESUMED_START" +%Y-%m-%dT%H:%M:%SZ)"
    else
      PHASE_STARTED_AT="$PREVIOUS_START"
    fi
  fi
fi

if [ "$PRESERVE_START" != "true" ] && [ "$CALIBRATE" = "true" ]; then
  RUN_IDS="$(gh api "repos/$GH_REPOSITORY/actions/workflows/opencode.yml/runs?per_page=20" --jq '[.workflow_runs[] | select(.conclusion=="success") | .id] | .[:8] | .[]' 2>/dev/null || true)"
  DURATIONS=()
  while IFS= read -r RUN_ID; do
    [ -n "$RUN_ID" ] || continue
    DURATION="$(gh api "repos/$GH_REPOSITORY/actions/runs/$RUN_ID/jobs?per_page=20" --jq '
      [.jobs[]?.steps[]? | select(.name=="Run OpenCode v2" and .conclusion=="success" and .started_at != null and .completed_at != null)
       | ((.completed_at|fromdateiso8601)-(.started_at|fromdateiso8601))]
      | if length > 0 then max else empty end
    ' 2>/dev/null || true)"
    if [[ "$DURATION" =~ ^[0-9]+$ ]] && [ "$DURATION" -ge 15 ] && [ "$DURATION" -le 7200 ]; then
      DURATIONS+=("$DURATION")
    fi
  done <<< "$RUN_IDS"
  if [ "${#DURATIONS[@]}" -ge 3 ]; then
    SORTED="$(printf '%s\n' "${DURATIONS[@]}" | sort -n)"
    COUNT="${#DURATIONS[@]}"
    P75_INDEX=$(((COUNT * 3 + 3) / 4 - 1))
    HISTORY="$(printf '%s\n' "$SORTED" | sed -n "$((P75_INDEX + 1))p")"
    if [[ "$HISTORY" =~ ^[0-9]+$ ]]; then ESTIMATE_SECONDS=$((HISTORY * SCALE)); fi
  fi
fi
if ! [[ "$ESTIMATE_SECONDS" =~ ^[0-9]+$ ]] || [ "$ESTIMATE_SECONDS" -lt 1 ]; then ESTIMATE_SECONDS=99; fi
if [ "$ESTIMATE_SECONDS" -gt 7200 ]; then ESTIMATE_SECONDS=7200; fi

PAYLOAD="$(jq -cn --arg phase "$PHASE" --arg detail "$DETAIL" --arg state "$STATE" \
  --arg color "$COLOR" --arg run_url "$RUN_URL" --arg updated_at "$UPDATED_AT" \
  --arg phase_started_at "$PHASE_STARTED_AT" --argjson estimate_seconds "$ESTIMATE_SECONDS" \
  --argjson elapsed_seconds "$ELAPSED_SECONDS" \
  '{phase:$phase,detail:$detail,state:$state,color:$color,run_url:$run_url,updated_at:$updated_at,phase_started_at:$phase_started_at,estimate_seconds:$estimate_seconds,elapsed_seconds:$elapsed_seconds}')"
BODY="$(jq -rn --arg phase "$PHASE" --arg detail "$DETAIL" --arg run_url "$RUN_URL" --arg payload "$PAYLOAD" \
  '"**Build progress · \($phase)**\n\n\($detail)\n\n[View GitHub Actions run](\($run_url))\n\n<!-- studio-build-progress:\($payload) -->"')"

if [ -n "$COMMENT_ID" ]; then
  gh api --method PATCH "repos/$GH_REPOSITORY/issues/comments/$COMMENT_ID" -f body="$BODY" >/dev/null
else
  gh api --method POST "repos/$GH_REPOSITORY/issues/$CARD_NUMBER/comments" -f body="$BODY" >/dev/null
fi
