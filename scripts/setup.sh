#!/usr/bin/env bash
# Fetches what the tests and the runs are built against. Nothing of it is part of this repository.
#
#   bash scripts/setup.sh          the test library, and a Python environment for the chain driver
#   bash scripts/setup.sh live     the same, and the encryption library of the live backend
#
#   PYTHON   interpreter the environment is made from, default python3. The chain driver needs
#            Python 3.9 or later. The live backend needs CPython 3.12 on x86-64 Linux.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p lib
[ -d lib/forge-std ] || git clone --depth 1 --branch v1.9.7 https://github.com/foundry-rs/forge-std lib/forge-std
PYTHON="${PYTHON:-python3}"
[ -x .venv/bin/python ] || "$PYTHON" -m venv .venv
.venv/bin/python -m pip install --quiet --upgrade pip
.venv/bin/python -m pip install --quiet -r backend/requirements.txt
if [ "${1:-}" = "live" ]; then
  .venv/bin/python -m pip install --quiet -r backend/requirements-openfhe.txt
fi
echo "libraries ready"
