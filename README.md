# xiProx OS Templates for Proxmox VE

Ready-made Linux and Windows VM templates for the **xiProx panel**, so you can set up a new Proxmox server with one command.

The template images (about 7.7 GB) are kept in a private **Cloudflare R2** bucket. This repo holds the scripts and the instructions. Running `restore-templates.sh` on a new Proxmox node does four things:

1. Downloads every template from R2.
2. Checks each file against its SHA-256 checksum.
3. Restores templates **9000â€“9005** to the node's storage.
4. Installs the Windows password hookscript.

---

## Contents

- [Templates](#templates)
- [Requirements](#requirements)
- [Step 1: Create a read-only R2 token](#step-1-create-a-read-only-r2-token)
- [Step 2: Install on a new Proxmox server](#step-2-install-on-a-new-proxmox-server)
- [Step 3: Verify](#step-3-verify)
- [Step 4: Add the node in the xiProx panel](#step-4-add-the-node-in-the-xiprox-panel)
- [Options](#options)
- [Updating templates (publish a new version)](#updating-templates-publish-a-new-version)
- [Repository layout](#repository-layout)
- [R2 bucket layout](#r2-bucket-layout)
- [Troubleshooting](#troubleshooting)
- [Security and licensing](#security-and-licensing)

---

## Templates

| VMID | Panel key | OS | Disk | Notes |
|---|---|---|---|---|
| 9000 | `ubuntu-2404` | Ubuntu 24.04 LTS | 3.5 GB | cloud-init, qemu-guest-agent, root login with password over SSH |
| 9001 | `ubuntu-2204` | Ubuntu 22.04 LTS | 2.2 GB | same as 9000 |
| 9002 | `debian-12` | Debian 12 | 3 GB | same as 9000 |
| 9003 | `rocky-9` | Rocky Linux 9 | 10 GB | same as 9000, plus guest-exec allowed under SELinux |
| 9004 | `alma-9` | AlmaLinux 9 | 10 GB | same as 9003 |
| 9005 | `windows-2022` | Windows Server 2022 Datacenter (evaluation) | 32 GB | VirtIO drivers, QEMU guest agent, Cloudbase-Init, RDP enabled |

All templates use cloud-init, so the panel can set the hostname, IP, gateway, DNS and password for each VM.

> **Windows plans need a disk of at least 40 GB.** Proxmox cannot shrink a disk. If a plan's disk is smaller than the template's 32 GB, deploying it fails with *"shrinking disks is not supported"*.

### How the Windows password works
Cloudbase-Init ignores the Cloud-Init password that Proxmox sets, so a hookscript sets it instead.

- The hookscript is `/var/lib/vz/snippets/win-cipassword.sh`, and template 9005 already points to it.
- After the VM starts, the hookscript waits for the QEMU guest agent.
- It then sets the **Administrator** password to the value in the VM's Cloud-Init tab, using `qm guest passwd`.
- When the panel resets the password and restarts the VM, the new password is applied the same way.

---

## Requirements

| Item | Value |
|---|---|
| Proxmox VE | 8.x or 9.x (tested on 9.x) |
| Access | `root` shell on the node (SSH or web console) |
| Free disk on `/var/lib/vz` | **about 10 GB**, used during download and deleted when finished |
| Free space on VM storage | about 70 GB thin-provisioned (actual use is much less) |
| VM storage | `local-zfs` or `local-lvm` (auto-detected), or any storage you name |
| Internet | outbound HTTPS to `*.r2.cloudflarestorage.com` |
| VMIDs | 9000â€“9005 should be free. Any that already exist are **skipped, never overwritten** |

If `rclone` is missing, the script installs it with `apt`.

---

## Step 1: Create a read-only R2 token

Do this once and reuse the token on every new server.

1. Open the Cloudflare dashboard and go to **R2 Object Storage â†’ Manage R2 API Tokens â†’ Create API token**.
2. Set these options:
   - **Permissions:** `Object Read only`
   - **Specify bucket(s):** `xiprox-templates` only
   - **TTL:** forever, or whatever you prefer
3. Click **Create** and copy these three values:
   - **Access Key ID**
   - **Secret Access Key**
   - **Endpoint** (`https://<account-id>.r2.cloudflarestorage.com`)

Keep these values in your password manager. **Never commit them to this repo.**

---

## Step 2: Install on a new Proxmox server

Log in to the new Proxmox node as `root` with SSH or **Shell** in the web UI.

### 2.1 Set the R2 credentials (for this shell session only)

```bash
export R2_ENDPOINT="https://<account-id>.r2.cloudflarestorage.com"
export R2_ACCESS_KEY_ID="<access key id>"
export R2_SECRET_ACCESS_KEY="<secret access key>"
```

> Start the line with a space (`  export ...`) so the secret stays out of your shell history, or run `history -c` when you are done.

### 2.2 Get the script

Use either option.

**Option A: download from R2 (no GitHub login needed)**

```bash
apt-get update -qq && apt-get install -y -qq rclone
export RCLONE_CONFIG_R2_TYPE=s3 RCLONE_CONFIG_R2_PROVIDER=Cloudflare \
       RCLONE_CONFIG_R2_ENDPOINT="$R2_ENDPOINT" \
       RCLONE_CONFIG_R2_ACCESS_KEY_ID="$R2_ACCESS_KEY_ID" \
       RCLONE_CONFIG_R2_SECRET_ACCESS_KEY="$R2_SECRET_ACCESS_KEY"
rclone copyto r2:xiprox-templates/v1/restore-templates.sh /root/restore-templates.sh
```

**Option B: download from GitHub (public repo)**

```bash
apt-get install -y -qq git
curl -fsSL -o /root/restore-templates.sh   https://raw.githubusercontent.com/Alfha240/xiprox-templates/main/restore-templates.sh
```

No GitHub login is needed. The repo is public, but the template images stay in the private R2 bucket, so the R2 credentials from Step 2.1 are still required.

### 2.3 Run it

```bash
bash /root/restore-templates.sh            # auto: local-zfs if present, else local-lvm
# or choose the storage yourself:
bash /root/restore-templates.sh local-lvm
```

The run takes about **2â€“15 minutes**, depending on network and disk speed (a test on a 1 Gbit node took 2 minutes). Example output:

```
[12:58:01] target storage: local-zfs
[12:58:01] downloading templates from r2:xiprox-templates/v1
...
[13:02:40] checking SHA256 sums
templates/vzdump-qemu-9000-....vma.zst: OK
...
[13:02:58] restoring 9000
[13:03:20] restoring 9001
...
[13:06:10] done:
      VMID NAME                 STATUS     MEM(MB)    BOOTDISK(GB) PID
      9000 tpl-ubuntu-2404      stopped    1024              3.50 0
      ...
      9005 tpl-windows-2022     stopped    4096             32.00 0

Panel node settings for this server:
  VM Storage : local-zfs
  Templates  : ubuntu-2404:9000, ubuntu-2204:9001, debian-12:9002, rocky-9:9003, alma-9:9004, windows-2022:9005
```

The downloaded files are deleted automatically when the run finishes.

### 2.4 Clean up

```bash
rm -f /root/restore-templates.sh
unset R2_ENDPOINT R2_ACCESS_KEY_ID R2_SECRET_ACCESS_KEY ${!RCLONE_CONFIG_R2_@}
```

---

## Step 3: Verify

```bash
qm list | awk 'NR==1 || ($1>=9000 && $1<=9005)'         # 6 templates
for id in 9000 9001 9002 9003 9004 9005; do echo -n "$id: "; qm config $id | grep -c '^template: 1'; done
ls -l /var/lib/vz/snippets/win-cipassword.sh            # hookscript present
pvesm status | grep -E '^local '                        # 'local' storage active
grep -A3 '^dir: local$' /etc/pve/storage.cfg            # content includes 'snippets'
```

**Quick test clone (optional):**

```bash
qm clone 9002 999 --name test-debian --full 0
qm set 999 --ciuser root --cipassword 'Test@12345' --ipconfig0 ip=dhcp
qm start 999 && sleep 60 && qm agent 999 ping && echo "guest agent OK"
qm stop 999 && qm destroy 999 --purge
```

---

## Step 4: Add the node in the xiProx panel

1. **Create an API token on the new node** (web UI â†’ *Datacenter â†’ Permissions â†’ API Tokens â†’ Add*):
   - User: `root@pam`
   - Token ID: `xiprox`
   - **Privilege Separation: unchecked**
   - Copy the secret. Proxmox shows it only once.
2. **Add the node in the panel** (*Admin â†’ Nodes â†’ Add*):

| Field | Value |
|---|---|
| Host / API URL | `https://<node-ip>:8006` |
| Node name | from `hostname` on the node, e.g. `pve` |
| API token | `root@pam!xiprox=<secret>` |
| VM storage | what the script printed (`local-zfs` / `local-lvm`) |
| Bridge | `vmbr0` (or your bridge) |
| Templates | `ubuntu-2404:9000, ubuntu-2204:9001, debian-12:9002, rocky-9:9003, alma-9:9004, windows-2022:9005` |
| Console FQDN | the domain only, **without** `https://` (e.g. `gold.example.com`) |

3. Add the node's IP pool (IPs, gateway, netmask), then deploy a test VM from the panel.

---

## Options

All options are environment variables set before `bash restore-templates.sh`.

| Variable | Default | Purpose |
|---|---|---|
| `R2_ENDPOINT` | *(required)* | R2 S3 endpoint URL |
| `R2_ACCESS_KEY_ID` | *(required)* | R2 access key |
| `R2_SECRET_ACCESS_KEY` | *(required)* | R2 secret key |
| `R2_BUCKET` | `xiprox-templates` | bucket name |
| `R2_PREFIX` | `v1` | template version folder (`v1`, `v2`, â€¦) |
| `VMID_OFFSET` | `0` | add this to every VMID. `VMID_OFFSET=800` restores to 9800â€“9805, which is useful for testing next to existing templates |
| 1st argument | auto | target storage name |

Examples:

```bash
R2_PREFIX=v2 bash restore-templates.sh                 # install a newer template version
VMID_OFFSET=800 bash restore-templates.sh local-lvm    # test restore to 9800-9805
```

### Replacing existing templates with a new version
The script never overwrites a VMID that already exists. To replace a template:

```bash
qm destroy 9000 --purge          # only if no VM is a linked clone of it!
R2_PREFIX=v2 bash restore-templates.sh
```

> Before you destroy a template, check for linked clones: `grep -l 'base-9000-disk' /etc/pve/qemu-server/*.conf`. The panel makes full clones by default, so usually there are none.

---

## Updating templates (publish a new version)

Run this after you change or rebuild a template on a node. Use the node that holds the "master" templates.

1. Create an R2 token with **Object Read & Write** on `xiprox-templates`. Use it only for publishing.
2. On that node, clone this repo and run the publish script:

```bash
git clone https://github.com/Alfha240/xiprox-templates.git /root/xiprox-templates
cd /root/xiprox-templates
export R2_ENDPOINT=... R2_ACCESS_KEY_ID=... R2_SECRET_ACCESS_KEY=...   # read+write token
bash scripts/publish-templates.sh v2
```

The publish script does the following:

- Checks that 9000â€“9005 are templates.
- Backs them up with `vzdump` (zstd).
- Writes `SHA256SUMS`.
- Uploads everything to `r2:xiprox-templates/v2/` and verifies the upload with `rclone check`.
- Refuses to overwrite a version folder that already exists, so old versions stay available.

3. Change the `PREFIX` default in `restore-templates.sh` to `v2` and commit it. Also note the change in the changelog below.
4. To save space, delete old versions from the R2 dashboard once no one needs them.

### Changelog

| Version | Date | Changes |
|---|---|---|
| `v1` | 2026-12-04 | First upload: Ubuntu 24.04/22.04, Debian 12, Rocky 9, Alma 9, Windows Server 2022. Linux templates include an empty `/etc/machine-id` fix so systemd-networkd works on clones. |

---

## Repository layout

```
xiprox-templates/
â”œâ”€â”€ README.md                      this page
â”œâ”€â”€ restore-templates.sh           install templates on a Proxmox node (from R2)
â”œâ”€â”€ scripts/
â”‚   â”œâ”€â”€ publish-templates.sh       back up templates and upload a new version to R2
â”‚   â””â”€â”€ win-cipassword.sh          Windows Cloud-Init password hookscript (copy of the one in R2)
â””â”€â”€ .gitignore
```

## R2 bucket layout

```
xiprox-templates/                          (private bucket)
â””â”€â”€ v1/
    â”œâ”€â”€ README.md
    â”œâ”€â”€ restore-templates.sh
    â”œâ”€â”€ SHA256SUMS                          checked on every restore
    â”œâ”€â”€ snippets/win-cipassword.sh
    â””â”€â”€ templates/
        â”œâ”€â”€ vzdump-qemu-9000-....vma.zst    Ubuntu 24.04    ~ 715 MB
        â”œâ”€â”€ vzdump-qemu-9001-....vma.zst    Ubuntu 22.04    ~ 795 MB
        â”œâ”€â”€ vzdump-qemu-9002-....vma.zst    Debian 12       ~ 370 MB
        â”œâ”€â”€ vzdump-qemu-9003-....vma.zst    Rocky 9         ~ 685 MB
        â”œâ”€â”€ vzdump-qemu-9004-....vma.zst    Alma 9          ~ 665 MB
        â””â”€â”€ vzdump-qemu-9005-....vma.zst    Windows 2022    ~ 4.5 GB
```

---

## Troubleshooting

| Problem | Fix |
|---|---|
| `set R2_ENDPOINT` / `set R2_ACCESS_KEY_ID` | The variables are not exported in this shell. Repeat Step 2.1. |
| `AccessDenied` / `403` from rclone | The token is wrong, has expired, or is not allowed to read the `xiprox-templates` bucket. |
| `SignatureDoesNotMatch` | The secret key was copied wrong, or the server clock is wrong. Run `timedatectl set-ntp true`. |
| `sha256sum: WARNING: ... did NOT match` | The download is corrupted. Run the script again; it downloads again from the start. |
| `no local-zfs or local-lvm storage` | Pass your storage name: `bash restore-templates.sh <storage>` (see `pvesm status`). |
| `VMID 900X already exists - skipped` | That VMID is already in use. Remove it first or use `VMID_OFFSET`. |
| `No space left on device` | `/var/lib/vz` needs about 10 GB free during the download. Free up space, or put the temporary download folder on another disk by changing `WORK` at the top of `restore-templates.sh`. |
| Windows VM password does not change | Check that the hookscript exists, that `qm config <vmid>` shows `hookscript: local:snippets/win-cipassword.sh`, and that the guest agent is running (`qm agent <vmid> ping`). Look at `journalctl -t win-cipassword`. |
| Linux clone has no network | Make sure the panel's IP, gateway and bridge are correct. The templates already include the machine-id fix. |
| Panel deploy fails with *shrinking disks* | The plan's disk is smaller than the template (Windows is 32 GB). Use a plan with at least 40 GB. |

---

## Security and licensing

- **Keep the R2 bucket private.** Do not enable public access or an `r2.dev` URL.
- **This GitHub repo is public.** It contains only scripts and docs; anyone can read it, so review every change for secrets before you push.
- **Never commit secrets.** That includes R2 keys, Proxmox API tokens, panel `.env` files and template build passwords. `.gitignore` blocks the most common ones.
- Use **separate tokens**: read-only for installing, read+write only for publishing. Rotate them if they leak.
- Template 9005 is a **Windows Server 2022 evaluation**. For production, each customer VM needs a valid Windows Server license, for example SPLA through your provider. Do not redistribute the image publicly.
- The Linux templates are built from the official cloud images of their distributions.
