#!/bin/bash
# xiProx OS templates: download and restore ready-made VM templates on a Proxmox VE node.
#
# Public (no account needed, Linux templates 9000-9004):
#   curl -fsSL https://templates.baremont.in/install.sh | bash
#   bash restore-templates.sh [storage]
#
# Private R2 bucket (all templates incl. Windows 9005; needs your R2 keys):
#   R2_ENDPOINT=https://<account>.r2.cloudflarestorage.com \
#   R2_ACCESS_KEY_ID=... R2_SECRET_ACCESS_KEY=... bash restore-templates.sh [storage]
#
# storage: where the template disks go (default: local-zfs if it exists, else local-lvm).
# A VMID that already exists is skipped, never overwritten.
# Options: TEMPLATE_URL (public base URL), TEMPLATE_VERSION (default v1),
#          ONLY="9000 9002" (restore only these), VMID_OFFSET=800 (restore to 9800+),
#          R2_BUCKET (default xiprox-templates).
set -euo pipefail

TEMPLATE_URL=${TEMPLATE_URL:-https://templates.baremont.in}
VERSION=${TEMPLATE_VERSION:-${R2_PREFIX:-v1}}
BUCKET=${R2_BUCKET:-xiprox-templates}
WORK=/var/lib/vz/dump/xiprox-tpl-import
ONLY=${ONLY:-}
OFFSET=${VMID_OFFSET:-0}

log() { echo "[$(date +%T)] $*"; }
die() { echo "ERROR: $*" >&2; exit 1; }
want() { [ -z "$ONLY" ] || [[ " $ONLY " == *" $1 "* ]]; }

[ "$(id -u)" = 0 ] || die "run as root"
command -v qmrestore >/dev/null || die "this is not a Proxmox VE host"

STORAGE=${1:-}
if [ -z "$STORAGE" ]; then
  if pvesm status | awk '{print $1}' | grep -qx local-zfs; then STORAGE=local-zfs
  elif pvesm status | awk '{print $1}' | grep -qx local-lvm; then STORAGE=local-lvm
  else die "no local-zfs or local-lvm storage; pass the storage name as the first argument"; fi
fi
pvesm status | awk '{print $1}' | grep -qx "$STORAGE" || die "storage '$STORAGE' not found (pvesm status)"
log "target storage: $STORAGE"

mkdir -p "$WORK"; cd "$WORK"
trap 'rm -rf "$WORK"' EXIT

if [ -n "${R2_ACCESS_KEY_ID:-}" ]; then
  # ---- private mode: rclone with your own R2 keys (nothing written to disk)
  : "${R2_ENDPOINT:?set R2_ENDPOINT}" "${R2_SECRET_ACCESS_KEY:?set R2_SECRET_ACCESS_KEY}"
  command -v rclone >/dev/null || { log "installing rclone"; DEBIAN_FRONTEND=noninteractive apt-get install -y -qq rclone >/dev/null; }
  export RCLONE_CONFIG_R2_TYPE=s3 RCLONE_CONFIG_R2_PROVIDER=Cloudflare RCLONE_CONFIG_R2_REGION=auto \
         RCLONE_CONFIG_R2_NO_CHECK_BUCKET=true RCLONE_CONFIG_R2_ENDPOINT="$R2_ENDPOINT" \
         RCLONE_CONFIG_R2_ACCESS_KEY_ID="$R2_ACCESS_KEY_ID" RCLONE_CONFIG_R2_SECRET_ACCESS_KEY="$R2_SECRET_ACCESS_KEY"
  log "source: r2:$BUCKET/$VERSION (private)"
  rclone copyto "r2:$BUCKET/$VERSION/SHA256SUMS" SHA256SUMS
  fetch() { rclone copyto "r2:$BUCKET/$VERSION/$1" "$1" --stats 30s --stats-one-line; }
else
  # ---- public mode: plain HTTPS download
  log "source: $TEMPLATE_URL/$VERSION (public)"
  curl -fsSL "$TEMPLATE_URL/$VERSION/SHA256SUMS" -o SHA256SUMS || die "cannot download $TEMPLATE_URL/$VERSION/SHA256SUMS"
  fetch() { mkdir -p "$(dirname "$1")"; curl -fL --retry 5 --retry-delay 3 -C - --progress-bar "$TEMPLATE_URL/$VERSION/$1" -o "$1"; }
fi

# pick files: templates we want + snippets
: > SUMS.sel
while read -r sum file; do
  case "$file" in
    templates/vzdump-qemu-*.vma.zst)
      id=$(basename "$file" | sed -E 's/vzdump-qemu-([0-9]+)-.*/\1/')
      want "$id" || continue
      if qm status $((id + OFFSET)) </dev/null >/dev/null 2>&1 || pct status $((id + OFFSET)) </dev/null >/dev/null 2>&1; then
        log "VMID $((id + OFFSET)) already exists - skipped"; continue; fi ;;
    snippets/*) ;;
    *) continue ;;
  esac
  echo "$sum  $file" >> SUMS.sel
done < SHA256SUMS
grep -q templates/ SUMS.sel || { log "nothing to restore"; exit 0; }

while read -r _ file; do log "downloading $file"; fetch "$file" </dev/null; done < SUMS.sel
log "checking SHA256 sums"
sha256sum -c SUMS.sel

# Windows password hookscript (only needed by the Windows template)
if [ -f snippets/win-cipassword.sh ]; then
  mkdir -p /var/lib/vz/snippets /var/lib/xiprox-winpw
  install -m 755 snippets/win-cipassword.sh /var/lib/vz/snippets/win-cipassword.sh
  content=$(pvesh get /storage/local --output-format json | python3 -c "import sys,json; print(json.load(sys.stdin).get('content',''))")
  case ",$content," in *,snippets,*) ;; *) pvesm set local --content "${content:+$content,}snippets"; log "enabled snippets on storage 'local'";; esac
fi

for f in templates/vzdump-qemu-*.vma.zst; do
  [ -f "$f" ] || continue
  id=$(( $(basename "$f" | sed -E 's/vzdump-qemu-([0-9]+)-.*/\1/') + OFFSET ))
  log "restoring $id"
  qmrestore "$f" "$id" --storage "$STORAGE" --unique 0 >/dev/null
  rm -f "$f"
done

log "done:"
qm list | awk -v o="$OFFSET" 'NR==1 || ($1>=9000+o && $1<=9005+o)'
cat <<MSG

Templates: ubuntu-2404:$((9000+OFFSET)), ubuntu-2204:$((9001+OFFSET)), debian-12:$((9002+OFFSET)), rocky-9:$((9003+OFFSET)), alma-9:$((9004+OFFSET))$( [ -f /var/lib/vz/snippets/win-cipassword.sh ] && qm status $((9005+OFFSET)) >/dev/null 2>&1 && echo ", windows-2022:$((9005+OFFSET))" )
VM storage: $STORAGE
Clone one:  qm clone $((9002+OFFSET)) 100 --name my-vm --full 1 && qm set 100 --ciuser root --cipassword 'ChangeMe!' --ipconfig0 ip=dhcp && qm start 100
MSG
