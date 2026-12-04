#!/bin/bash
# xiProx OS templates: download from Cloudflare R2 and restore on a Proxmox node.
#
#   R2_ENDPOINT=https://<account>.r2.cloudflarestorage.com \
#   R2_ACCESS_KEY_ID=... R2_SECRET_ACCESS_KEY=... \
#   bash restore-templates.sh [storage]
#
# storage: where the template disks go (default: local-zfs if it exists, else local-lvm).
# Restores VMIDs 9000-9005; a VMID that already exists is skipped, never overwritten.
# VMID_OFFSET=800 restores to 9800-9805 instead (for testing next to existing templates).
# Also installs the Windows password hookscript (Cloud-Init password -> Administrator).
set -euo pipefail

BUCKET=${R2_BUCKET:-xiprox-templates}
PREFIX=${R2_PREFIX:-v1}
WORK=/var/lib/vz/dump/xiprox-tpl-import

log() { echo "[$(date +%T)] $*"; }
die() { echo "ERROR: $*" >&2; exit 1; }

[ "$(id -u)" = 0 ] || die "run as root"
command -v qmrestore >/dev/null || die "this is not a Proxmox VE host"
: "${R2_ENDPOINT:?set R2_ENDPOINT}" "${R2_ACCESS_KEY_ID:?set R2_ACCESS_KEY_ID}" "${R2_SECRET_ACCESS_KEY:?set R2_SECRET_ACCESS_KEY}"

STORAGE=${1:-}
if [ -z "$STORAGE" ]; then
  if pvesm status | awk '{print $1}' | grep -qx local-zfs; then STORAGE=local-zfs
  elif pvesm status | awk '{print $1}' | grep -qx local-lvm; then STORAGE=local-lvm
  else die "no local-zfs or local-lvm storage; pass the storage name as the first argument"; fi
fi
pvesm status | awk '{print $1}' | grep -qx "$STORAGE" || die "storage '$STORAGE' not found (pvesm status)"
log "target storage: $STORAGE"

command -v rclone >/dev/null || { log "installing rclone"; DEBIAN_FRONTEND=noninteractive apt-get install -y -qq rclone >/dev/null; }

# rclone remote from environment only; nothing written to disk
export RCLONE_CONFIG_R2_TYPE=s3 RCLONE_CONFIG_R2_PROVIDER=Cloudflare RCLONE_CONFIG_R2_REGION=auto \
       RCLONE_CONFIG_R2_NO_CHECK_BUCKET=true RCLONE_CONFIG_R2_ENDPOINT="$R2_ENDPOINT" \
       RCLONE_CONFIG_R2_ACCESS_KEY_ID="$R2_ACCESS_KEY_ID" RCLONE_CONFIG_R2_SECRET_ACCESS_KEY="$R2_SECRET_ACCESS_KEY"

mkdir -p "$WORK"
log "downloading templates from r2:$BUCKET/$PREFIX"
rclone copy "r2:$BUCKET/$PREFIX/" "$WORK/" --transfers 4 --stats 30s --stats-one-line
cd "$WORK"
log "checking SHA256 sums"
sha256sum -c SHA256SUMS

# Windows password hookscript (referenced by template 9005)
mkdir -p /var/lib/vz/snippets /var/lib/xiprox-winpw
install -m 755 snippets/win-cipassword.sh /var/lib/vz/snippets/win-cipassword.sh
content=$(pvesh get /storage/local --output-format json | python3 -c "import sys,json; print(json.load(sys.stdin).get('content',''))")
case ",$content," in *,snippets,*) ;; *) pvesm set local --content "${content:+$content,}snippets"; log "enabled snippets on storage 'local'";; esac

for f in templates/vzdump-qemu-*.vma.zst; do
  id=$(( $(basename "$f" | sed -E 's/vzdump-qemu-([0-9]+)-.*/\1/') + ${VMID_OFFSET:-0} ))
  if qm status "$id" >/dev/null 2>&1 || pct status "$id" >/dev/null 2>&1; then
    log "VMID $id already exists - skipped"; continue
  fi
  log "restoring $id"
  qmrestore "$f" "$id" --storage "$STORAGE" --unique 0 >/dev/null
done

rm -rf "$WORK"
log "done:"
qm list | awk -v o="${VMID_OFFSET:-0}" 'NR==1 || ($1>=9000+o && $1<=9005+o)'
cat <<MSG

Panel node settings for this server:
  VM Storage : $STORAGE
  Templates  : ubuntu-2404:9000, ubuntu-2204:9001, debian-12:9002, rocky-9:9003, alma-9:9004, windows-2022:9005
MSG
