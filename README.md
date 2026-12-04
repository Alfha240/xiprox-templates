# Proxmox VE Cloud-Init Templates

Free, ready-made **Linux VM templates for Proxmox VE**. One command downloads them, verifies them and installs them as Proxmox templates. After that you can clone a new VM in seconds and set its user, password, SSH key and IP with Cloud-Init.

```bash
curl -fsSL https://templates.baremont.in/install.sh | bash
```

No account or key is needed. The images are hosted on Cloudflare.

---

## Contents

- [Templates](#templates)
- [Requirements](#requirements)
- [Install](#install)
- [Create a VM from a template](#create-a-vm-from-a-template)
- [Options](#options)
- [Verify](#verify)
- [Use with the xiProx panel](#use-with-the-xiprox-panel)
- [Troubleshooting](#troubleshooting)
- [For maintainers](#for-maintainers)
- [Security](#security)
- [Changelog](#changelog)

---

## Templates

| VMID | OS | Disk | Download |
|---|---|---|---|
| 9000 | Ubuntu 24.04 LTS | 3.5 GB | ~ 715 MB |
| 9001 | Ubuntu 22.04 LTS | 2.2 GB | ~ 795 MB |
| 9002 | Debian 12 | 3 GB | ~ 370 MB |
| 9003 | Rocky Linux 9 | 10 GB | ~ 685 MB |
| 9004 | AlmaLinux 9 | 10 GB | ~ 665 MB |

Every template has the following:

- It is built from the **official cloud image** of its distribution.
- **cloud-init** is installed. Proxmox's *Cloud-Init* tab sets the user, password, SSH keys, IP and DNS.
- **qemu-guest-agent** is installed and enabled, so Proxmox shows the VM's IP and shutdown works properly.
- **SSH login with a password is enabled**, so the password from the Cloud-Init tab works over SSH.
- It is clean: there is **no root password, no SSH host keys, no authorized keys** and an empty `machine-id`. Every VM generates its own keys and its own ID on first boot.
- It uses a VirtIO SCSI disk, a VirtIO network card and a serial console.
- On Rocky and Alma, SELinux allows guest-agent commands.

You can make the disk bigger when you create a VM. You cannot make it smaller than the template.

> A Windows Server template is not included. Microsoft's license does not allow sharing Windows images publicly.

---

## Requirements

| Item | Value |
|---|---|
| Proxmox VE | 8.x or 9.x |
| Access | `root` shell on the node (SSH, or *Shell* in the web UI) |
| Free space in `/var/lib/vz` | about 4 GB during the download. It is freed when the install finishes |
| VM storage | `local-zfs` or `local-lvm` (auto-detected), or any storage you name |
| VMIDs | 9000–9004. A VMID that is already in use is **skipped, never overwritten** |

---

## Install

Run this on the Proxmox node as `root`:

```bash
curl -fsSL https://templates.baremont.in/install.sh | bash
```

To choose the storage yourself:

```bash
curl -fsSL https://templates.baremont.in/install.sh | bash -s -- local-lvm
```

If you prefer to read the script before you run it:

```bash
curl -fsSL -o restore-templates.sh https://templates.baremont.in/restore-templates.sh
less restore-templates.sh
bash restore-templates.sh            # or: bash restore-templates.sh <storage>
```

The script works in these steps:

1. It picks the storage (`local-zfs`, otherwise `local-lvm`).
2. It reads `SHA256SUMS` and skips any VMID that already exists.
3. It downloads the templates over HTTPS. Interrupted downloads resume.
4. It checks every file against its **SHA-256 checksum**.
5. It restores each template with `qmrestore` and then deletes the downloaded file.

The install takes about 2–10 minutes. Example output:

```
[13:10:55] target storage: local-zfs
[13:10:55] source: https://templates.baremont.in/v1 (public)
[13:10:56] downloading templates/vzdump-qemu-9000-....vma.zst
...
[13:12:40] checking SHA256 sums
templates/vzdump-qemu-9000-....vma.zst: OK
...
[13:12:41] restoring 9000
...
[13:13:05] done:
      VMID NAME                 STATUS     MEM(MiB)   BOOTDISK(GiB) PID
      9000 tpl-ubuntu-2404      stopped    1024               3.50 0
      9001 tpl-ubuntu-2204      stopped    1024               2.20 0
      9002 tpl-debian-12        stopped    1024               3.00 0
      9003 tpl-rocky-9          stopped    1024              10.00 0
      9004 tpl-alma-9           stopped    1024              10.00 0
```

---

## Create a VM from a template

**From the web UI:**

1. Right-click a template and choose **Clone**. Pick **Mode: Full Clone**.
2. Open the new VM and go to **Hardware → Hard Disk → Disk Action → Resize** to make the disk bigger.
3. Go to **Cloud-Init** and set the user, password, SSH public key and IP config (for example `ip=dhcp`, or a static IP with a gateway).
4. **Start** the VM.

**From the shell** (VM 100, Debian 12, 2 cores, 2 GB RAM, 20 GB disk, static IP):

```bash
qm clone 9002 100 --name my-debian --full 1
qm set 100 --cores 2 --memory 2048
qm resize 100 scsi0 20G
qm set 100 --ciuser root --cipassword 'Str0ng!Pass' \
          --ipconfig0 ip=203.0.113.10/24,gw=203.0.113.1 --nameserver 1.1.1.1
qm start 100
```

Use `--ipconfig0 ip=dhcp` if your network has DHCP. Add an SSH key with `--sshkeys ~/.ssh/id_ed25519.pub`.

---

## Options

Set these as environment variables before the command, for example `ONLY="9000 9002" bash restore-templates.sh`.

| Variable | Default | Purpose |
|---|---|---|
| 1st argument | auto | target storage (`local-zfs`, `local-lvm`, `ceph-pool`, …) |
| `ONLY` | all | restore only these VMIDs, e.g. `ONLY="9000 9002"` |
| `VMID_OFFSET` | `0` | add this to every VMID. `VMID_OFFSET=100` gives 9100–9104 |
| `TEMPLATE_VERSION` | `v1` | which template version to download |
| `TEMPLATE_URL` | `https://templates.baremont.in` | download server (for a mirror) |

Examples:

```bash
ONLY="9000" bash restore-templates.sh                   # only Ubuntu 24.04
VMID_OFFSET=100 bash restore-templates.sh local-lvm     # use VMIDs 9100-9104
```

To replace a template with a newer version, first make sure no VM is a linked clone of it (`grep -l base-9000-disk /etc/pve/qemu-server/*.conf`). Then run:

```bash
qm destroy 9000 --purge
TEMPLATE_VERSION=v2 ONLY=9000 bash restore-templates.sh
```

---

## Verify

```bash
qm list | awk 'NR==1 || ($1>=9000 && $1<=9004)'
for id in 9000 9001 9002 9003 9004; do echo -n "$id template="; qm config $id | grep -c '^template: 1'; done
```

---

## Use with the xiProx panel

1. Create an API token on the node: **Datacenter → Permissions → API Tokens → Add**. Use user `root@pam`, token ID `xiprox`, and **uncheck Privilege Separation**.
2. In the panel, go to **Admin → Nodes → Add** and fill in these fields:

| Field | Value |
|---|---|
| API URL | `https://<node-ip>:8006` |
| API token | `root@pam!xiprox=<secret>` |
| VM storage | the storage the script used |
| Templates | `ubuntu-2404:9000, ubuntu-2204:9001, debian-12:9002, rocky-9:9003, alma-9:9004` |
| Console FQDN | your domain only, without `https://` |

---

## Troubleshooting

| Problem | Fix |
|---|---|
| `cannot download .../SHA256SUMS` | The node cannot reach the internet or DNS. Check with `curl -I https://templates.baremont.in/install.sh`. |
| `sha256sum: WARNING ... did NOT match` | The download is corrupted. Run the command again. |
| `no local-zfs or local-lvm storage` | Pass a storage name: `... \| bash -s -- <storage>` (see `pvesm status`). |
| `VMID 900X already exists - skipped` | That VMID is already in use. Use `VMID_OFFSET` or remove the old one first. |
| `No space left on device` | Free some space in `/var/lib/vz`, or install one template at a time with `ONLY=`. |
| VM has no network | Check the IP, gateway and bridge in the *Cloud-Init* and *Hardware* tabs, then click **Regenerate Image** in the Cloud-Init tab. |
| Password login does not work | Set the password in the Cloud-Init tab **before the first boot**. For a VM that has already booted, change it and reboot. |
| VM shows no IP in Proxmox | Turn on **Options → QEMU Guest Agent** for the VM. |

---

## For maintainers

The project uses two Cloudflare R2 buckets:

| Bucket | Access | Content |
|---|---|---|
| `xiprox-templates-public` | public, via `templates.baremont.in` | `install.sh`, `restore-templates.sh`, `v1/SHA256SUMS`, `v1/templates/9000–9004` |
| `xiprox-templates` | private, needs R2 keys | everything in the public bucket, plus Windows Server 2022 (9005) and its password hookscript |

**To install from the private bucket** (on your own servers, including Windows), set R2 keys and the script switches to rclone automatically:

```bash
export R2_ENDPOINT=https://<account-id>.r2.cloudflarestorage.com
export R2_ACCESS_KEY_ID=<read-only key>  R2_SECRET_ACCESS_KEY=<secret>
bash restore-templates.sh
```

**To publish a new version** after you rebuild the templates on a node, use an R2 read+write token:

```bash
bash scripts/publish-templates.sh v2
```

This uploads to the private bucket. Then copy the Linux templates to the public bucket with the same rclone steps, upload a `SHA256SUMS` that lists only the public files, change the default version in `restore-templates.sh`, and add a line to the changelog.

**Files in this repo:**

```
install.sh                    one-line installer (downloads restore-templates.sh and runs it)
restore-templates.sh          download, verify and restore templates
scripts/publish-templates.sh  back up templates and upload a new version to R2
scripts/win-cipassword.sh     hookscript that applies the Cloud-Init password on Windows VMs
```

---

## Security

- Downloads use HTTPS, and **every file is checked against SHA-256** before it is restored.
- The templates contain no passwords, no SSH keys and no host keys. Each VM generates its own on first boot.
- Read the script before you run it if you prefer. The [Install](#install) section shows how.
- Maintainers: never commit R2 keys, API tokens or build passwords. `.gitignore` blocks the most common ones.

---

## Changelog

| Version | Date | Changes |
|---|---|---|
| `v1` | 2026-12-04 | First release: Ubuntu 24.04, Ubuntu 22.04, Debian 12, Rocky 9, AlmaLinux 9 |

## License

The scripts are under the MIT License. Each OS image is covered by the license of its distribution.
