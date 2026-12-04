#!/bin/bash
# Back up templates 9000-9005 from THIS Proxmox node and upload them to Cloudflare R2
# as a new version folder (v1, v2, ...). Run it after you rebuild or change a template.
#
#   R2_ENDPOINT=https://<account>.r2.cloudflarestorage.com \
#   R2_ACCESS_KEY_ID=... R2_SECRET_ACCESS_KEY=... \
#   bash scripts/publish-templates.sh v2
#
# Needs a read+write R2 token. restore-templates.sh, README.md and
# scripts/win-cipassword.sh are taken from this repo checkout.
set -euo pipefail

VERSION=${1:?usage: publish-templates.sh <version folder, e.g. v2>}
BUCKET=${R2_BUCKET:-xiprox-templates}
IDS="9000 9001 9002 9003 9004 9005"
HERE=$(cd "$(dirname "$0")/.." && pwd)
STAGE=/var/lib/vz/dump/xiprox-tpl-publish

: "${R2_ENDPOINT:?set R2_ENDPOINT}" "${R2_ACCESS_KEY_ID:?set R2_ACCESS_KEY_ID}" "${R2_SECRET_ACCESS_KEY:?set R2_SECRET_ACCESS_KEY}"
command -v rclone >/dev/null || DEBIAN_FRONTEND=noninteractive apt-get install -y -qq rclone >/dev/null
export RCLONE_CONFIG_R2_TYPE=s3 RCLONE_CONFIG_R2_PROVIDER=Cloudflare RCLONE_CONFIG_R2_REGION=auto \
       RCLONE_CONFIG_R2_NO_CHECK_BUCKET=true RCLONE_CONFIG_R2_ENDPOINT="$R2_ENDPOINT" \
       RCLONE_CONFIG_R2_ACCESS_KEY_ID="$R2_ACCESS_KEY_ID" RCLONE_CONFIG_R2_SECRET_ACCESS_KEY="$R2_SECRET_ACCESS_KEY"

if rclone lsf "r2:$BUCKET/$VERSION/" 2>/dev/null | grep -q .; then
  echo "r2:$BUCKET/$VERSION already has files - pick a new version name" >&2; exit 1
fi

for id in $IDS; do qm config "$id" | grep -q '^template: 1' || { echo "VM $id is not a template on this node" >&2; exit 1; }; done

rm -rf "$STAGE"; mkdir -p "$STAGE/templates" "$STAGE/snippets"
echo "== backing up $IDS"
vzdump $IDS --dumpdir "$STAGE/templates" --compress zstd --mode stop --quiet 1
rm -f "$STAGE"/templates/*.log
install -m 755 "$HERE/scripts/win-cipassword.sh" "$STAGE/snippets/win-cipassword.sh"
install -m 755 "$HERE/restore-templates.sh" "$STAGE/restore-templates.sh"
install -m 644 "$HERE/README.md" "$STAGE/README.md"
( cd "$STAGE" && sha256sum templates/*.vma.zst snippets/win-cipassword.sh > SHA256SUMS )

echo "== uploading to r2:$BUCKET/$VERSION"
rclone copy "$STAGE" "r2:$BUCKET/$VERSION/" --transfers 4 --s3-upload-concurrency 8 --s3-chunk-size 64M --stats 60s --stats-one-line
rclone check "$STAGE" "r2:$BUCKET/$VERSION/" --one-way
rm -rf "$STAGE"
echo "== done. Restore it with: R2_PREFIX=$VERSION bash restore-templates.sh"
