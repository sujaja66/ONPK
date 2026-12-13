#!/usr/bin/env bash
# Connects GitHub's webhook to the EventListener in local minikube.
#
# minikube is not reachable from the internet, so GitHub cannot call it directly.
# smee.io (GitHub's own recommended webhook proxy) receives the event, and the
# smee client on this machine forwards it to the EventListener.
#
#   SMEE_URL=https://smee.io/<channel> ./tekton/triggers/forward-webhooks.sh
#
# Keep it running while you push tags. The GitHub signature is checked by the
# EventListener itself, so a forged event through smee is rejected.
set -euo pipefail
: "${SMEE_URL:?set SMEE_URL to the smee.io channel the GitHub webhook points to}"
LOCAL_PORT="${LOCAL_PORT:-8090}"

kubectl port-forward svc/el-tasklist-listener "${LOCAL_PORT}:8080" >/dev/null &
PF_PID=$!
trap 'kill "$PF_PID" 2>/dev/null' EXIT
sleep 2
echo "Forwarding ${SMEE_URL} -> EventListener (localhost:${LOCAL_PORT}). Ctrl+C to stop."
npx --yes smee-client@5 --url "$SMEE_URL" --target "http://localhost:${LOCAL_PORT}/"
