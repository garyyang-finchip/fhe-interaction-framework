#!/usr/bin/env bash
# Runs the matching case of the specification against the reference contracts and records the result.
#
#   bash scripts/evidence-run.sh live       on a local node, with the threshold BFV backend;
#                                           writes deployments/anvil (evidence, recorded steps, documents)
#   bash scripts/evidence-run.sh replay     on a local node, replaying the recorded steps; needs no
#                                           encryption library; writes work/replay
#   bash scripts/evidence-run.sh rehearsal  as replay, treating the local node as a public network:
#                                           funding by budget, real waiting, balances returned
#   bash scripts/evidence-run.sh sepolia    on Sepolia, replaying the recorded steps;
#                                           writes deployments/sepolia
#
#   DEPLOYER_PK   key of the funded deployer; every other account of the run is derived from it.
#                 Required for sepolia. On a local node the first default key of the node is used.
#   RPC_URL       JSON-RPC endpoint (SEPOLIA_RPC_URL is accepted as well). Required for sepolia.
#                 For the local modes a node is started and stopped by this script unless RPC_URL is set.
#   TIP_WEI       priority fee per gas on a public network, default 200000000 (0.2 gwei)
#   PYTHON        interpreter, default .venv/bin/python (made by scripts/setup.sh)
#
# A replay computes nothing: it sends the transactions of the recorded run, with the commitments
# of its objects, and checks what the ledger does. Gas limits come from the node. On a public
# network nothing is sent unless the deployer balance covers the budget of the run, and what the
# role accounts do not spend is returned to the deployer at the end. If a run stops half way,
# run the same command again: it starts over with fresh contracts.
set -euo pipefail

MODE="${1:-replay}"
cd "$(dirname "$0")/.."
[ -d lib/forge-std ] && [ -x .venv/bin/python ] || bash scripts/setup.sh
PYTHON="${PYTHON:-.venv/bin/python}"
RPC_URL="${RPC_URL:-${SEPOLIA_RPC_URL:-}}"
RECORDED="deployments/anvil/artifacts.json"
mkdir -p work

# The test files are left out of the build: the run does not need them.
forge build --skip test > work/build.log 2>&1 || { cat work/build.log; exit 1; }

NODE_PID=""
start_node() {
  [ -n "$RPC_URL" ] && return
  PORT="${PORT:-8545}"
  anvil --silent --port "$PORT" ${1:-} > work/node.log 2>&1 &
  NODE_PID=$!
  trap '[ -n "$NODE_PID" ] && kill "$NODE_PID" 2> /dev/null || true' EXIT
  RPC_URL="http://127.0.0.1:$PORT"
  sleep 2
}

case "$MODE" in
  live)
    start_node
    rm -rf work/live
    "$PYTHON" backend/loop.py --rpc "$RPC_URL" --backend openfhe --work work/live --out deployments/anvil \
      --run-tag "${RUN_TAG:-$(date -u +%Y%m%d)-local}"
    ;;
  replay)
    start_node
    rm -rf work/replay
    "$PYTHON" backend/loop.py --rpc "$RPC_URL" --backend recorded --artifacts "$RECORDED" \
      --work work/replay/objects --out work/replay
    ;;
  rehearsal)
    start_node "--block-time 1"
    rm -rf work/rehearsal
    "$PYTHON" backend/loop.py --rpc "$RPC_URL" --backend recorded --artifacts "$RECORDED" --rehearse \
      --short-window "${SHORT_WINDOW:-40}" --work work/rehearsal/objects --out work/rehearsal
    ;;
  sepolia)
    : "${DEPLOYER_PK:?set DEPLOYER_PK}"
    : "${RPC_URL:?set RPC_URL}"
    rm -rf work/sepolia
    rm -f deployments/sepolia/evidence.json deployments/sepolia/evidence.json.part-*
    STATUS=0
    "$PYTHON" backend/loop.py --rpc "$RPC_URL" --backend recorded --artifacts "$RECORDED" \
      --work work/sepolia/objects --out deployments/sepolia --run-tag "${RUN_TAG:-$(date -u +%Y%m%d)-sepolia}" \
      2>&1 | tee work/sepolia.log || STATUS=$?
    if [ -f deployments/sepolia/evidence.json ]; then
      "$PYTHON" backend/pack.py pack deployments/sepolia/evidence.json > work/sepolia.parts
      echo
      echo "The record of the run is deployments/sepolia/evidence.json. To copy it out of a terminal,"
      echo "print these parts one at a time and keep each of them whole:"
      sed 's/^/  cat /' work/sepolia.parts
    fi
    exit "$STATUS"
    ;;
  *)
    echo "usage: bash scripts/evidence-run.sh <live|replay|rehearsal|sepolia>"
    exit 1
    ;;
esac
