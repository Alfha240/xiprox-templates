#!/bin/bash
# One-line installer:  curl -fsSL https://templates.baremont.in/install.sh | bash
# With a storage name: curl -fsSL https://templates.baremont.in/install.sh | bash -s -- local-lvm
set -euo pipefail
URL=${TEMPLATE_URL:-https://templates.baremont.in}
f=$(mktemp /root/xiprox-restore.XXXXXX.sh)
curl -fsSL "$URL/restore-templates.sh" -o "$f"
rc=0; TEMPLATE_URL="$URL" bash "$f" "$@" </dev/null || rc=$?
rm -f "$f"; exit $rc
