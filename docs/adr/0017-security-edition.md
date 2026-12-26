# ADR-0017: ZeeOS Security edition: offensive tools plus defense against rogue AI agents and incidents

- Status: Proposed
- Date: 2026-12-26
- Deciders: owner; architect (Claude); reviewer (Codex)
- Refs: #403, ADR-0016 (amended here), ADR-0008, ADR-0012

## Context

The owner decided on 2026-12-26 to have:

- a **separate edition** next to the main ZeeOS, built from the same base, with:
  - **offensive** tools: Fedora's tools preinstalled **and** the Kali box from ADR-0016;
  - **defensive** tools that protect the machine against:
    - **AI agents going rogue**, meaning an agent that runs commands, reads secrets or reaches the network beyond what the user meant;
    - ordinary **cybersecurity incidents**, such as malware, persistence and unexpected logins or devices.
- an edition that stays **fast**.

The main ZeeOS edition targets people switching from Windows or macOS, and it stays unchanged.

ADR-0016 put podman, distrobox, nmap, wireshark and tcpdump into the single image. This ADR moves that placement into the new edition. Everything else in ADR-0016 still applies:

- the `zeeos-security` script and its dry-run mode;
- the rootful, SELinux-unconfined Kali box and its caveats;
- the scope file, audit log and intrusive-call confirmation for `zeeos-sec-mcp`;
- no wordlists, exploit databases or model weights in the image.

ADR-0016's file still says "Proposed", although its PR (#367) merged after review. By the ADR README's rule that makes it Accepted. The PR for this ADR fixes that status line.

**Size, measured on 2026-12-26** with `dnf5 install --assumeno --setopt=install_weak_deps=False` in a `fedora:44` container:

- **Result:** about 2.0 GiB installed on aarch64 that the aarch64 lock doesn't already have. x86_64 is similar (501 MiB of downloads compared with 476 MiB on aarch64).
- **Largest:**

  | Package | Installed size |
  |---|---|
  | `scap-security-guide` | 826 MiB |
  | `llvm-libs`, pulled in by hashcat's OpenCL runtime | 135 MiB |
  | `clamav-data` | 108 MiB |
  | `wireshark-cli` | 98 MiB |
  | `hashcat` | 71 MiB |
  | `openscap` | 65 MiB |

- **Missing from Fedora 44 on both arches:** `sqlmap`, `nikto`, `clamav-update`, `python3-volatility3`.
- **Limits:**
  - GitHub caps a release asset at 2 GiB.
  - v1.0.0's images are 1.40 GB (aarch64 ISO), 1.43 GB (x86_64 ISO) and 1.49 GB (UTM zip).

## Options

1. **Where the edition lives**
   - **a. A kiwi profile `security` in the same description, with edition-only lock entries.** This mirrors how the `oem` profile and its oem-only lock entries work today.
   - **b. A second image description tree.** Rejected: it duplicates `config.xml`, the overlays and the pin tooling.
2. **Rogue-agent containment**
   - **a. Trust the agent client's own permission prompts.** Rejected: the agent itself enforces them, and that agent is the thing being defended against.
   - **b. Run agents as a separate Unix user.** Strong, but it breaks access to the project in the user's home folder and to the Wayland socket, and it needs sudo for every launch.
   - **c. Run each agent in a transient systemd user unit, in a dedicated slice, wrapped in bubblewrap.** The OS enforces the limits, not the agent. The project folder is the only writable path. No new privileges. Network goes through an allowlist. One kill switch covers the slice.
3. **Incident detection and response**
   - **a. Always-on network IDS (Suricata) plus antivirus scanning.** CPU and RAM cost on every boot, which conflicts with "fast".
   - **b. Lightweight always-on detection plus on-demand heavy tools.**
     - Always on: auditd rules, an AIDE baseline, USBGuard and btrfs snapshots.
     - Started by hand: Suricata, ClamAV, Lynis, rkhunter and the OpenSCAP scan.

## Decision

1. **Edition = kiwi profile `security` (1a).**
   - **Images:**
     - `zeeos-security-<ver>-x86_64.iso`
     - `zeeos-security-<ver>-aarch64.iso`
     - `zeeos-security-<ver>-aarch64.utm.zip`
   - **Signing:** all three are signed by the same `SHA256SUMS`.
   - **Identity:** `os-release` gains `VARIANT="Security"` and `VARIANT_ID=security`, from a `zeeos-release-security` subpackage. The main edition's `os-release` doesn't change.
   - **Size budget:** each image must stay under 1.9 GiB, which leaves room below the 2 GiB asset cap. The build fails if an image goes over.
2. **Preinstalled offensive set** (Fedora RPMs, pinned like everything else):
   - `podman`, `distrobox`
   - `nmap`, `nmap-ncat`, `masscan`, `hping3`, `socat`
   - `wireshark`, `wireshark-cli`, `tcpdump`
   - `john`, `hydra`, `aircrack-ng`, `ettercap`
   - `radare2`, `binwalk`, `yara`

   **Not preinstalled:**
   - `hashcat`, because of its 135 MiB OpenCL closure. `zeeos-security setup --fedora-extras` installs it with dnf.
   - Burp Suite, Metasploit, sqlmap, nikto and the rest of Kali. They come from the Kali box, as in ADR-0016.
3. **Preinstalled defensive set**, with the cheap tools on by default and the heavy ones installed but off:

   | Package | Default | Role |
   |---|---|---|
   | `audit` (auditd) | **on** | Exec and file-access rules for the agent slice and for credential paths |
   | `aide` | **on** (daily timer) | File-integrity baseline of `/usr`, `/etc` and `/boot`. The first baseline is made at first boot |
   | `usbguard` | **on** | Devices plugged in at first boot are allowed. New devices are blocked until the user allows them in a dialog |
   | `snapper` | **on** | Btrfs snapshots of `/` before each dnf transaction and every hour. Used to roll back after an incident |
   | `bubblewrap` | used by the agent jail | Filesystem sandbox |
   | `suricata` | off | Network IDS. `zeeos-ir ids on` starts it |
   | `clamav` (scanner only) | off | On-demand scans. Signatures are downloaded at first use, since `clamav-data` (108 MiB) isn't shipped |
   | `lynis`, `rkhunter`, `openscap-scanner` | off | Started by hand from `zeeos-ir audit`. The 826 MiB `scap-security-guide` isn't shipped; `zeeos-ir audit --scap` installs it |
   | `sleuthkit` | off | Forensics |

   `fail2ban` isn't shipped, because ADR-0012 ships no sshd and there are no login services to protect.
4. **Rogue-agent containment: `zeeos-agent` (2c).** Agent clients (Claude Code, Codex CLI, local-model runners, or any command) are started as `zeeos-agent run [--net <profile>] [--project <dir>] -- <cmd>`. The agent runs as a transient systemd user unit in `zeeos-agents.slice`:
   - **Filesystem (bubblewrap):**
     - Read-write: only `--project` (default: the current folder) and a private `$HOME` overlay for the agent's own config.
     - Read-only: `/usr`, `/etc`.
     - **Not visible:** `~/.ssh`, `~/.gnupg`, `~/.local/share/keyrings`, `~/.mozilla`, browser profiles, `~/.config/zeeos/security/` (the scope file), and the audit and IR state.
   - **Privileges:**
     - `NoNewPrivileges=yes`, so the agent can't use sudo, setuid binaries or polkit.
     - No access to the Podman socket or the Kali box.
     - Inside the jail, an agent reaches security tools only through `zeeos-sec-mcp`, with ADR-0016's scope and confirmation rules.
   - **Resources:** `MemoryMax`, `CPUQuota` and `TasksMax` per agent, with defaults of 4 GiB, 200% and 512. A runaway loop or fork bomb is capped and can't freeze the desktop.
   - **Network:**
     - Agent traffic is matched by its cgroup with firewalld/nftables.
     - The default profile `api` allows only HTTPS to the hosts listed in `/etc/zeeos/agent-net/api.list`. The shipped list holds the common model API hosts, and the user can edit it.
     - Other profiles: `none`, `api`, `web` (all HTTPS), `full`. `full` needs a desktop confirmation through `kdialog`.
     - Denied connections are logged.
   - **Kill switch:**
     - `zeeos-agent kill`, a panel button and the shortcut **Meta+Shift+Esc** all stop every unit in `zeeos-agents.slice` at once.
     - `zeeos-agent freeze` pauses the agents instead, through the cgroup freezer, so their state can be inspected.
   - **Watch:**
     - auditd tags every exec and every write outside the project from the slice.
     - `zeeos-agent log` shows a readable timeline.
     - A desktop notification fires when an agent:
       - tries a hidden credential path;
       - is denied on the network;
       - hits its memory or task cap.
   - **Agents can't turn it off:** the slice limits, the nft rules and the audit rules are owned by root. The jail has no path to change them.
   - **Plain processes:** a process not started through `zeeos-agent` is a normal user process. The guide says to start agents only through `zeeos-agent`. `zeeos-agent wrap claude` installs a shim that does this for a named client.
5. **Incident response: `zeeos-ir`.** A root-run CLI. Every action that changes the system supports `--dry-run` and asks first.
   - `zeeos-ir status`: AIDE drift, recent USBGuard blocks, agent alerts, failed logins, open listening ports, and new systemd units, cron jobs or autostart entries since the last baseline.
   - `zeeos-ir isolate` / `unisolate`: firewalld panic mode, which cuts all network at once. `unisolate` asks for confirmation.
   - `zeeos-ir collect`:
     - Writes a timestamped, read-only triage bundle under `/var/lib/zeeos-ir/` with: the journal, audit logs, process tree, sockets, persistence locations (systemd units, timers, cron, XDG autostart, shell rc files), `rpm -Va`, and the AIDE report.
     - Each file's SHA-256 is recorded in a manifest.
   - `zeeos-ir snapshot` / `rollback <id>`: a snapper snapshot, and a rollback that takes effect at the next boot. Rollback always takes a snapshot of the current state first.
   - `zeeos-ir ids on|off`, `zeeos-ir scan [path]` and `zeeos-ir audit [--scap]` run the heavy tools on demand.
6. **Speed is part of the edition's acceptance.**
   - Only auditd, AIDE's daily timer, USBGuard and snapper run by default.
   - Idle RAM must stay under the harness's 1200 MB limit, the same gate as the main edition.
   - The UTM bundle defaults change for both editions, tracked separately:
     - GPU-accelerated display (`virtio-gpu-gl-pci`), once it is verified in UTM.
     - A larger disk.
     - CPU and RAM that also suit an 8 GB Mac.
7. **Ownership and work**, at most 3 Claude agents at once:
   - **image-builder:** the `security` profile and its package blocks; edition-only lock marking in `build/pin/`; `build-iso.sh` edition switch and size budget; `zeeos-release-security`.
   - **ci-engineer:** build, boot, utm-disk and release matrices. The edition builds on tags and on PRs that touch its paths, to protect the self-hosted Mac runners. Also `release-assets.sh`, `verify-release.sh` and `release-notes.sh`.
   - **security/tools/ (new, owner to assign):** `zeeos-agent`, `zeeos-ir`, `zeeos-security` and `zeeos-sec-mcp`, each with self-tests: jail escape attempts, denied network, kill-switch timing, and IR dry-run.
   - **vm-integrator:** guest markers.
     - `ZEEOS_SECTOOLS_OK`, as in ADR-0016.
     - `ZEEOS_DEFENSE_OK auditd=… aide=… usbguard=… snapper=…`.
     - `ZEEOS_AGENTJAIL_OK`: inside the guest, a jailed command can't read `~/.ssh` and can't reach a host outside the allowlist, and `kill` ends it within 2 s.
   - **desktop-shell:** Security menu category, kill-switch panel button and shortcut, USBGuard prompt.
   - **docs-writer:** an edition guide covering authorized use only, running agents through `zeeos-agent`, and an incident playbook.

## Consequences

- **What users get:**
  - An offensive toolkit, and a machine that contains AI agents by default.
  - The system can detect and roll back changes, isolate itself from the network in one command, and collect evidence.
- **The main edition** is unchanged in size, services and boot time.
- **CI and release load:**
  - CI load roughly doubles on tags; PRs build the edition only when its paths change.
  - Release pages gain three images.
  - `docs/release/manual-gate.md` and the verify scripts no longer assume a fixed set of three files.
- **Agent jail limits:**
  - It covers only processes started through it.
  - It isn't a sandbox against the logged-in user or against root.
  - The Kali box stays rootful and unconfined, per ADR-0016, and is deliberately not reachable from the jail.
- **USBGuard:**
  - It can block a keyboard plugged in after first boot.
  - The prompt and a recovery note ("plug the device in at the login screen, then allow it") are part of desktop-shell's work.
- **snapper:** snapshots use disk space. The default retention is 10 hourly, 7 daily and 5 pre/post-transaction snapshots.
- **ClamAV and SCAP:** both need a network download at first use.

## What would flip this decision

- **An image goes over 1.9 GiB** → move Wireshark (GUI) and radare2 to `--fedora-extras` first. Shipping images split into parts isn't allowed.
- **The cgroup-matched nft rules or bubblewrap can't hold the jail on one arch** → don't ship `zeeos-agent` on that arch until a fixed version passes `ZEEOS_AGENTJAIL_OK`. Never ship a jail that doesn't hold.
- **The owner wants the defensive layer in the main edition too** → write a new ADR that moves items 3–5 into the common packages. The offensive tools stay out of the main edition.
- **Idle RAM goes over the gate** → move snapper's hourly timer, then AIDE, to off by default.
