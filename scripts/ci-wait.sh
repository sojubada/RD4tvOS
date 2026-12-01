#!/usr/bin/env bash
# ci-wait.sh — 워크플로를 디스패치하지 않고, 방금 푸시로 생긴 run 을 안전하게 기다린다.
#
# 손으로 폴링하다 두 가지에 걸렸다.
#   1) push 직후 새 run 이 아직 안 생겨 --limit 1 이 '직전' run 을 집었다. 그래서
#      즉시 completed 로 빠져나와 끝난 줄 알았다.
#   2) 제한 횟수를 다 쓰고 루프가 조용히 끝나도 그 뒤 단계가 그대로 진행됐다.
# 둘 다 여기서 막는다.
#
#   사용: scripts/ci-wait.sh <workflow.yml> [최소_run_id] [최대_대기_분]
set -euo pipefail

WF="${1:?워크플로 파일 이름이 필요하다 (예: app.yml)}"
MIN_ID="${2:-0}"          # 이 값보다 큰 run 만 받아들인다. 직전 run 을 잡지 않기 위해서다.
MAX_MIN="${3:-30}"

REPO="${REPO:-sojubada/RD4tvOS}"
deadline=$(( $(date +%s) + MAX_MIN * 60 ))

# --- 1. 새 run 이 나타날 때까지 (최대 3분)
RID=""
appear_deadline=$(( $(date +%s) + 180 ))
while [ -z "$RID" ]; do
  cand="$(gh run list --repo "$REPO" --workflow="$WF" --limit 1 \
            --json databaseId -q '.[0].databaseId' 2>/dev/null || true)"
  if [ -n "$cand" ] && [ "$cand" -gt "$MIN_ID" ] 2>/dev/null; then
    RID="$cand"
    break
  fi
  if [ "$(date +%s)" -ge "$appear_deadline" ]; then
    echo "ERROR: $WF 의 새 run(> $MIN_ID)이 3분 안에 나타나지 않았다" >&2
    exit 1
  fi
  sleep 6
done
echo "run=$RID  https://github.com/$REPO/actions/runs/$RID"

# --- 2. 끝날 때까지
while :; do
  st="$(gh run view "$RID" --repo "$REPO" --json status,conclusion \
          -q '.status+" "+(.conclusion//"-")')"
  case "$st" in
    completed*) echo "DONE: $st"; break;;
  esac
  if [ "$(date +%s)" -ge "$deadline" ]; then
    echo "TIMEOUT: ${MAX_MIN}분이 지나도 끝나지 않았다 (RID=$RID, 상태=$st)" >&2
    exit 2
  fi
  sleep 15
done

echo "$RID"
