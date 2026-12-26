# ADR-0016: Security tooling: Kali via Distrobox, a native Fedora tool set, and a scoped AI agent bridge

- Status: Accepted (PR #367 merged after review)
- Date: 2026-12-09
- Deciders: owner; architect (Claude); reviewer (Codex)
- Refs: #366

## Context

The owner wants ZeeOS to:

- run the Kali Linux security tools;
- ship AI agent tools that can drive Kali and the other security tools.

Constraints from accepted decisions:

- **ADR-0001:** the base is Fedora 44. Kali is Debian-based (`.deb`, apt, its own repo signing key). Mixing apt and dnf on one root, or converting Kali packages, breaks dependency resolution and updates on both sides.
- **ADR-0008:** every RPM in the image is pinned in a per-arch closure lock. Whatever ships in the ISO has to come from Fedora repos or a ZeeOS rebuild.
- **ADR-0012:**
  - firewalld uses the `public` zone with inbound deny, and SELinux is enforcing.
  - sshd isn't installed.
  - dnf5-automatic applies security updates.
- **ADR-0006 and hard rule 2:** no proprietary assets in the image, and everything shipped needs a license entry.
- **Hard rule 3:** Wayland only, so no X11 sessions.
  - Xwayland is already in both locks, for X11 apps inside the Plasma Wayland session.
  - This ADR adds no X session.
- **Arch parity:** x86_64 and aarch64 both ship. Kali publishes `kali-rolling` container images for amd64 and arm64.

Today the image has none of this: no Podman, Distrobox, nmap or Wireshark (checked against `build/arch/x86_64/packages.lock` on main, 2026-12-09). PR #365 adds Konsole, so a terminal will exist.

## Options

**1. How Kali tools get onto ZeeOS**

- **a. Add Kali's apt repo, or convert its packages, on the host.** Rejected: two package managers on one root, plus an unpinned third-party repo inside the image. This breaks ADR-0008 and the security-update path in ADR-0012.
- **b. A separate Kali VM (UTM/QEMU).** Strong isolation, but heavy. The tools end up on another network stack and filesystem, and it duplicates what Kali already ships as a VM image.
- **c. Kali in a Distrobox container (Podman), pulled on first use.**
  - The official `docker.io/kalilinux/kali-rolling` image runs as a container.
  - It shares the user's home folder and Wayland socket with the host, so Kali tools run from Konsole and appear in the app menu via `distrobox-export`.
  - Updates come from Kali's own apt, inside the container only.
  - ZeeOS never redistributes Kali bits, so ADR-0006 isn't affected.
- **d. Fedora's own security packages only.** Fully pinned and SELinux-labelled, but a fraction of Kali's catalogue.

**2. Rootless or rootful container**

- Rootless Podman can't open raw sockets on the host network namespace. That breaks SYN scans, packet capture and wireless tools, which are a large part of the reason to want Kali.
- A rootful box (`distrobox create --root`) can, but every entry asks for admin rights through sudo/polkit.

**3. AI agent integration**

- **a. Preinstall a vendor agent CLI** (for example Claude Code or Codex CLI). Most are under proprietary licenses or need accounts and API keys, which conflicts with hard rule 2 and with shipping no secrets.
- **b. Ship an open, ZeeOS-owned MCP server that exposes the tools; leave the agent client to the user.** Any MCP-capable client the user installs can use it: a vendor CLI, an open-source client, or a local model.
- **c. Build a ZeeOS agent with a bundled local model.** Multi-GB model weights in the ISO, model licensing questions, and a large new component to maintain.

## Decision

1. **Kali through Distrobox (1c), with Fedora's native tools as a base layer (1d).**
   - **Image packages** (Fedora repos, pinned in both locks):
     - `podman`, `distrobox`
     - `nmap`, `wireshark` (Qt), `tcpdump`
     - plus their closures
   - **Not in the ISO:** the rest of the Fedora security set (for example `john`, `hashcat`, `sqlmap`, `aircrack-ng`, where Fedora packages them on both arches). `zeeos-security setup --fedora-extras` installs them with dnf, so the base ISO stays small.
   - **`zeeos-security setup`** (a ZeeOS script, GPL-3.0-or-later) does these steps, each only after the user confirms it:
     - Creates the box with `distrobox create --root --name kali --image docker.io/kalilinux/kali-rolling:latest`.
     - Installs `kali-linux-headless` in the box. `--full` installs `kali-linux-default` instead.
     - Exports the chosen GUI apps to the Plasma menu under a **Security** category.
     - Adds the user to the `wireshark` group for host captures.
   - **Every step is idempotent and supports `--dry-run`.**
   - **Live session:** the command runs there too. The container is stored in RAM and doesn't persist, and the script prints a warning saying so.
2. **The Kali box is rootful (2), and the cost is accepted.** Root-only tools are the main reason to run Kali. Admin rights are asked for once per session through polkit. That is the same consent model as `sudo nmap -sS` on the host.
3. **AI integration: ZeeOS ships `zeeos-sec-mcp`, an open MCP server (3b). No agent client is preinstalled.**
   - **What it is:**
     - Python, GPL-3.0-or-later.
     - Runs per user over stdio. No network listener, so ADR-0012's inbound deny is unchanged.
   - **Tools it exposes:**
     - A typed `nmap` scan, with parsed XML results.
     - `tcpdump`/`tshark` capture to a file, with a time and size cap.
     - `kali_run`: runs one tool from a closed allowlist in the `kali` box. There is no generic exec tool.
       - Each allowlisted tool has a typed argument schema: named options with typed values and a target field. Anything not in the schema is rejected (fail closed), and the command is passed as an argument vector.
       - Interpreters, shells and script runners (`python*`, `perl`, `ruby`, `bash`, `sh`, `env`, `xargs`, and tools with an exec or script option such as `nmap --script` or `msfconsole -x`) are not on the allowlist. Their effects can't be checked from argv.
       - The target field is the only source of network targets and is checked against the scope. Options that take hosts, files or scripts are not exposed.
       - The allowlist is a reviewed file in the package and is not editable through MCP.
     - `list_scope`.
   - **Scope enforcement (required, not optional):**
     - Every network-touching call is checked against `~/.config/zeeos/security/scope.toml`, a list of allowed hosts and CIDRs that the user edits.
     - If there's no scope file, or the target is outside it, the call is refused.
     - The server never edits the scope file.
   - **Limit of these controls:** Distrobox shares `$HOME` with the box, and the box is rootful. These checks govern what an agent can ask the MCP server to do. They are not a boundary against code that already runs in the box or on the host, for example a script the user wrote or ran by hand. The MCP server therefore never offers a way to run such code. Keeping `scope.toml` and `audit.jsonl` out of reach of box processes (for example a root-owned path outside the shared home) is a requirement for the build PR.
   - **Audit log:**
     - Every call goes to the append-only `~/.local/state/zeeos/security/audit.jsonl`: timestamp, tool, argv, target, exit code, and the SHA-256 of the output.
     - The server has no tool to delete or rotate it.
   - **Confirmation:** a call marked `intrusive` (exploitation frameworks, brute force, write-capable sqlmap modes) needs `confirm=true` **and** an interactive `kdialog` yes/no on the desktop. An agent can't approve its own intrusive action.
   - **Setup:** `zeeos-security agent-config` prints the client config snippet for common MCP clients. It writes no API keys and installs no vendor software.
4. **Ownership.**
   - **image-builder:** package lists, locks, and wiring the script and MCP server into the image.
   - **desktop-shell:** the Security menu category and the `.desktop` entries.
   - **A new `security/tools/` tree** for `zeeos-security` and `zeeos-sec-mcp`. Owner to assign; `security/` is the closest existing owner.
   - **docs-writer:** a user guide on authorized use only, setting scope, and reading the audit log.
5. **Not in the default image:** no Kali image, no wordlists such as rockyou, no exploit databases, no model weights. All of these are pulled at the user's request.

## Consequences

- **Pros:**
  - Users get the real, current Kali catalogue on both arches.
  - The Fedora host stays pinned and keeps getting security updates.
  - ZeeOS redistributes nothing from Kali.
- **Image size:** roughly +150–250 MB, mostly Podman and Wireshark. Qt6 is already present. The size is checked in the build PR against the ISO size budget.
- **Kali updates:** they don't come from dnf5-automatic. The guide tells users to run `distrobox upgrade kali`, and `zeeos-security status` shows how long ago the box was last upgraded.
- **Rootful box:**
  - A compromised Kali tool runs as root in a container that shares the host network.
  - **SELinux does not confine the box.** `distrobox create --root` adds `--privileged` and `--security-opt label=disable`, which turns off Podman's label separation. The host stays enforcing, but the box runs unconfined and has no `container_t` isolation. A host-enforcing check does not detect this.
  - **Decision: this is accepted for v1.0.** The box is a trusted-user tool environment, not a sandbox. The box has full root over the shared network and the shared `$HOME`. The only containment is the ordinary container namespaces, not SELinux.
  - The build PR must not claim SELinux confinement for the box. `zeeos-security status` reports "unconfined rootful container", and the guide states it.
  - The guide says to use the box only for security work and not to mount sensitive host paths into it.
- **Firewall:** tools that need inbound connections (listeners, reverse shells, Responder) need a firewalld port opened by hand. ADR-0012's default doesn't change. The guide shows `firewall-cmd --add-port` with `--timeout`.
- **Wayland:** some Kali GUI tools are X11-only, for example parts of the Java stack. They run through Xwayland inside the Plasma Wayland session, and no X11 session is added.
- **Responsible use:**
  - Scope enforcement, the audit log and intrusive-call confirmation are a safety floor for AI-driven use.
  - They aren't a sandbox against a hostile user: a user can always run tools directly.
- **Testing:** the boot matrix gains a guest check for the image side (see the work below). The Kali pull is network-dependent and isn't part of `boot-test`. A nightly job can cover it later.
- **Follow-up work:**
  1. Image packages and locks.
  2. `zeeos-security` script with a dry-run self-test.
  3. `zeeos-sec-mcp`, with tests for scope refusal, the audit log and argv handling.
  4. Menu category.
  5. User guide.
  6. A guest-check marker on both arches: `ZEEOS_SECTOOLS_OK podman=… distrobox=… nmap=…`.

## What would flip this decision

- **Kali stops publishing an arm64 `kali-rolling` image** → aarch64 falls back to the Fedora set only, or to Option 1b.
- **The owner requires SELinux-confined execution for the Kali box** → stop and write a new ADR for a different container configuration (for example a hand-built Podman unit with a custom policy). Don't set SELinux to permissive on the host.
- **The image grows past its size budget** → move Wireshark out of the ISO and into `--fedora-extras`.
- **A widely used MCP client ships under an OSI license and the owner wants it preinstalled** → amend point 3 to preinstall that client, still with no keys.
