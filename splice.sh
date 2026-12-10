#!/usr/bin/env bash
set -euo pipefail

# Checks out an upstream OpenUsage release and adds Kimi to it.
#
# Usage: ./splice.sh <upstream-tag> [checkout-dir]     (default checkout: build/<tag>)
#
# The checkout still carries upstream's name, so its own tests run unchanged. Rename it before packaging:
#   python3 -I splice/apply.py brand <checkout-dir>

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
TAG="${1:?usage: ./splice.sh <upstream-tag> [checkout-dir]}"
CHECKOUT="${2:-$ROOT_DIR/build/$TAG}"

if [ -e "$CHECKOUT" ]; then
  echo "$CHECKOUT already exists; remove it or name another directory." >&2
  exit 1
fi

# Full history: upstream's build number is its commit count.
git clone --quiet --branch "$TAG" https://github.com/robinebers/openusage.git "$CHECKOUT"
python3 -I "$ROOT_DIR/splice/apply.py" kimi "$CHECKOUT"
echo "Spliced Kimi into $TAG at $CHECKOUT"
