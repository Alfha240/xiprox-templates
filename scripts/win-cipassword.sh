#!/bin/bash
# Proxmox hookscript: applies the VM's Cloud-Init password to the Windows Administrator
# account through the QEMU guest agent (Cloudbase-Init ignores Proxmox's password field).
# Runs only when the Cloud-Init password changed since it was last applied.
vmid=$1; phase=$2
if [ "$phase" = "post-start" ]; then
  # detach from the qm start task, which kills its children when it ends
  systemd-run --quiet --collect --unit="xiprox-winpw-$vmid-$(date +%s)" "$0" "$vmid" apply
  exit 0
fi
[ "$phase" = "apply" ] || exit 0
exec >>/var/log/xiprox-winpw.log 2>&1
log(){ echo "$(date -Is) vm $vmid: $*"; }
pw=$(qm cloudinit dump "$vmid" user 2>/dev/null | sed -n 's/^password: //p' | head -1)
[ -n "$pw" ] || exit 0
case "$pw" in \$*) log "password is hashed, cannot apply on Windows"; exit 0;; esac
state=/var/lib/xiprox-winpw/$vmid
sum=$(printf '%s' "$pw" | sha256sum | cut -d' ' -f1)
[ -f "$state" ] && [ "$(cat "$state")" = "$sum" ] && exit 0
user=$(qm config "$vmid" | sed -n 's/^ciuser: //p'); user=${user:-Administrator}
log "new Cloud-Init password, waiting for guest agent"
for i in $(seq 1 90); do qm agent "$vmid" ping >/dev/null 2>&1 && break; sleep 5; done
sleep 30
for try in 1 2 3 4 5; do
  if out=$(pvesh create /nodes/$(hostname)/qemu/$vmid/agent/set-user-password --username "$user" --password "$pw" 2>&1); then
    echo "$sum" > "$state"; log "password applied for $user"; exit 0
  fi
  log "attempt $try failed: $(echo "$out" | tail -1)"; sleep 20
done
log "FAILED to apply password for $user"
