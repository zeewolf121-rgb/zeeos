# Phase 6 plan: polish (Plymouth, login, first-run wizard, branding, install guides), manual gate, v1.0

**Exit criterion:** all of these on `main`, then the owner-only gate steps below (MISSION §13 item 6, §14, AUTOPILOT §8):

| # | Check | Arch | Evidence |
|---|---|---|---|
| 1 | `boot-test.yml` green on all four cells, and each serial log has `ZEEOS_BRANDING_OK …` (marker protocol below) and `ZEEOS_MEM` with idle RAM < 1.2 GB (MISSION §6) | x86_64, aarch64 | CI run |
| 2 | `install-test.yml` cases (a)–(d) still green; case (a) also prints `ZEEOS_BRANDING_OK …` and `ZEEOS_FIRSTRUN_OK …` on the installed system | x86_64, aarch64 | CI run |
| 3 | `utm-test` cell green: the bundle's disk boots to `OEM_MARKERS` (`vm/markers.sh`), `ZEEOS_HARDENING_OK … autoupdate=on`, `ZEEOS_BRANDING_OK …` and, once the test preset's seed disk has created the first user (Phase 5 rule: only a CI preset may seed a user), `ZEEOS_DESKTOP_READY` and `ZEEOS_FIRSTRUN_OK …` | aarch64 | CI run |
| 4 | `lint.yml` green with the install guides in `docs/user/` and a `CHANGELOG.md` `v1.0.0` section that `scripts/release-notes.sh` picks up | — | CI run |
| 5 | Secret scan and CVE scan green on `main` (`security.yml`) | — | CI run |
| 6 | A `release.yml` run on an owner-pushed `v1.0.0-rc.N` publishes both ISOs, the UTM bundle, `SHA256SUMS` and `SHA256SUMS.minisig`, and `verify-release` passes | both | CI run + release page |
| 7 | The owner closes the **Manual gate: v1.0.0-rc.N** issue (MISSION §14) and tags `v1.0.0` | both | issue + release page |

Checks 1–5 are agent work. Checks 6 and 7 are owner actions; autopilot only reports readiness (AUTOPILOT §8).

**Boot chain:** unchanged on both architectures. Plymouth and its theme go into the initramfs that dracut (x86_64, aarch64 installed) or kiwi-ng (live ISO, oem disk) already builds. Fedora doesn't sign initramfs images, and shim/GRUB/kernel signatures stay Fedora's (ADR-0004). The GRUB theme already exists (`branding/grub/`) and stays a GRUB-read file, not a signed one. The SDDM theme and wizard are userland QML. No new EFI binary and no kernel change, so Secure Boot on x86_64 and aarch64 is proven again by Phase 5's `ZEEOS_SECUREBOOT` check in exit check 1.

## Scope rules for this phase

- **Decisions before code.** ADR-0014 (P6-1) picks: the first-run wizard's form (a QML app run by the `qml` runtime from `qt6-qtdeclarative`, a plasma-setup page, or a Calamares page; it must cover Calamares installs **and** the oem/UTM disk, so a Calamares-only page doesn't qualify on its own), when it runs (first graphical login of each new user; never in the live session; re-runnable from System Settings), its privacy items and their defaults, how "auto" light/dark works, and the OS identity (`/etc/os-release` `NAME`/`ID_LIKE`, `generic-release` vs `fedora-release`, per Fedora's remix trademark guidelines; this also fixes plasma-setup's "Powered by Fedora Linux" from #278). P6-4 and P6-5 implement the accepted ADR.
- **No compiled code** for the wizard or the SDDM theme (the P3-3 rule). If the chosen form needs C++, that's a `decision` issue, not a workaround.
- **The wizard calls `zee-layout set <mode>`** (phase-3 note) and the existing theme/accent tools (`plasma-apply-colorscheme`, `plasma-apply-lookandfeel`). It doesn't edit panel or keymap files itself.
- **English only** (ADR-0009). The wizard, SDDM theme and guides ship `en_US` strings only; no language page in the wizard. ADR-0009 is still **Proposed** in `docs/adr/`; this plan follows the owner decision it records (MISSION §4, §13). Accepting it is an orchestrator task (P6-A).
- **Asset paths are fixed here** so P6-2/P6-3 (art) and P6-4 (wiring) run in parallel:
  - `branding/logo/` → `/usr/share/pixmaps/zeeos-logo*.svg`, `/usr/share/icons/hicolor/scalable/apps/zeeos.svg` (`LicenseRef-ZeeOS-Trademarks`, ADR-0006)
  - `branding/plymouth/zeeos/` → `/usr/share/plymouth/themes/zeeos/` (`zeeos.plymouth` + images, a `script` or `two-step` theme)
  - `branding/sddm/zeeos/` → `/usr/share/sddm/themes/zeeos/` (`metadata.desktop`, `Main.qml`, light/dark)
  - `desktop/firstrun/` → the wizard and its autostart entry, copied like `desktop/live/overlay/`
- **Serial markers keep working.** Plymouth must not swallow the serial console: the image keeps `console=ttyS0`/`ttyAMA0` as the last console, so markers still reach the harness. `rhgb quiet splash` goes on the graphical console only.
- **Install guides are user docs** (`docs/user/`, docs-writer). They link to `security/VERIFY.md` and `security/SECURE-BOOT.md` instead of copying them.
- **Workflow edits are orchestrator tasks** (`needs-human`). Agents write the scripts and guest checks; each runs locally with a fixture or dry-run mode.

## Marker protocol (fixed here so P6-5, P6-6 and P6-7 can run in parallel)

```
ZEEOS_BRANDING_CHECK                          # announce; without it the harness checks nothing new
ZEEOS_BRANDING_OK plymouth=zeeos sddm=zeeos os=ZeeOS logo=<present|missing>
ZEEOS_BRANDING_FAIL <item>: <reason>
ZEEOS_FIRSTRUN_CHECK                          # installed/oem systems with the test preset only
ZEEOS_FIRSTRUN_OK layout=<windows|mac|hybrid> theme=<light|dark|auto> accent=<#rrggbb> privacy=<preset-name>
ZEEOS_FIRSTRUN_FAIL <step>: <reason>
```

`ZEEOS_BRANDING_*` comes from a guest check unit (P6-7) that reads `plymouth-set-default-theme`, the SDDM `Current=` theme and `/etc/os-release`. It runs on every live boot, and on installed/oem systems only when a test preset installed it (Phase 4 rule). `ZEEOS_FIRSTRUN_*` comes from the wizard's unattended mode (`--preset <file>`, P6-5), which applies the preset through the same code path as the UI, then reads the result back (`zee-layout get`, `kdeglobals`). The harness fails the cell if the announce appears without its `_OK` (with `THEME_TIMEOUT`) or a `_FAIL` appears. junit gets `branding`, `firstrun` and `idle_ram_mb` properties.

## Issues (concurrency cap: MISSION §11)

Labels on every issue: `agent:<agent>`, `model:<model>`, `phase:6`, `arch:<arch>`, and `parallel-safe` or `blocked-by:#N`; extra labels in the column.

| ID | Title | Agent | Model | Arch | Labels | Budget | Deps |
|---|---|---|---|---|---|---|---|
| P6-1 | ADR-0014 first-run wizard and OS identity (scope rules above); weigh both arches' boot chains for the Plymouth/initramfs change | architect | claude | both | `decision` | small 15 | — `parallel-safe` |
| P6-2 | Logo and Plymouth theme (carries #10's logo and boot-splash parts; `/branding` has wallpapers, GRUB and Aurorae, but no logo or Plymouth yet): `branding/logo/`, `LICENSES/LicenseRef-ZeeOS-Trademarks.txt`, REUSE entries, `branding/plymouth/zeeos/`, PNG previews for the owner | theme-designer | codex | both | — | medium 40 | — `parallel-safe` (paths above) |
| P6-3 | SDDM theme `branding/sddm/zeeos/` (QML only, light/dark, accent `#3D7AE0`, uses the logo and default wallpaper, no user list on an empty system), wizard art (page icons) for P6-5, PNG previews | theme-designer | codex | both | — | medium 40 | P6-2 (logo) |
| P6-4 | Image wiring: copy `branding/logo/`, `branding/plymouth/zeeos/`, `branding/sddm/zeeos/` and `desktop/firstrun/` into the image; `plymouth-set-default-theme zeeos` and the initramfs rebuild for live, installed and oem; `/etc/sddm.conf.d/` `Current=zeeos`; os-release per ADR-0014; wizard packages via `dnf repoquery`; refresh both locks; keep the serial console last | image-builder | claude | both | — | medium 40 | P6-1 (packages, os-release); `parallel-safe` with P6-2/3/5 (paths above) |
| P6-5 | First-run wizard `desktop/firstrun/` per ADR-0014: pages layout mode (calls `zee-layout set`), theme light/dark/auto, accent, privacy; done flag; System Settings entry to re-run; `--preset <file>` unattended mode that prints the `ZEEOS_FIRSTRUN_*` markers; offline self-test with fake `zee-layout` and `kwriteconfig6` | desktop-shell | claude | both | — | large 80 | P6-1 |
| P6-6 | Harness: `ZEEOS_BRANDING_*` in `vm/boot-test.sh`, `ZEEOS_BRANDING_*`/`ZEEOS_FIRSTRUN_*` in `vm/install-test.sh` and `vm/utm/utm-test.sh`; the test presets install the wizard preset and the check unit; `utm-test` gets a seed disk that creates the first user (closing #277's no-user gap, so `ZEEOS_DESKTOP_READY` can print; if plasma-setup can't be skipped from a seed disk, file a `build/` issue for image-builder); turn the report-only `ZEEOS_MEM` into a fail at idle RAM ≥ 1.2 GB; junit properties; fixture serial logs in `tests/` (pass, fail, no announce, RAM over) | vm-integrator | claude | both | — | medium 40 | — `parallel-safe` (marker protocol above) |
| P6-7 | `zeeos-branding-check` guest unit + script in `desktop/live/overlay/` (live: every boot; installed/oem: test preset only), printing the marker protocol; self-test against fake `/etc` and `/usr/share` trees | desktop-shell | claude | both | — | small 15 | — `parallel-safe` (marker protocol, paths above) |
| P6-8 | Install guides in `docs/user/`: Windows PC dual boot (Secure Boot on, BitLocker suspend, Fast Startup off, Rufus/Etcher, boot menu, MOK pointer), Intel Mac (Option key, T2 best effort), Apple Silicon UTM (ISO install and the `.utm.zip` bundle), VirtualBox/VMware/Hyper-V/QEMU, verifying a download (links `security/VERIFY.md`), the first-run wizard | docs-writer | claude | both | — | medium 40 | — `parallel-safe`; wizard section after P6-5 |
| P6-9 | `CHANGELOG.md` with a `v1.0.0` section from merged PRs, in the format `scripts/release-notes.sh` reads | docs-writer | claude | both | — | small 15 | P6-2…P6-8 merged |
| P6-10 | `docs/release/manual-gate.md`: the MISSION §14 checklist as a copyable issue body, with an evidence field per step (photo, `mokutil --sb-state`, `bcdedit /enum firmware` excerpt, Windows Update result, VM product/version), the ISO/bundle SHA-256 under test, and pass/fail per step | architect | claude | both | — | small 15 | — `parallel-safe` |

The Codex lane (P6-2 → P6-3) runs one issue at a time. P6-8 and P6-9 may run in the bounded Gemini lane instead (new files under `docs/user/` and `CHANGELOG.md` only, `autonomy:low-risk`, docs/AUTONOMY.md); the orchestrator then relabels `model:gemini`.

## Orchestrator and owner tasks (not opened by autopilot)

- **P6-A (orchestrator):** take ADR-0009 and ADR-0011 from Proposed to Accepted or Superseded through the ADR process (docs/adr/README.md), so Phase 6 builds on accepted decisions only.
- **P6-W1** `boot-test.yml` / `install-test.yml` / `build-iso.yml`: rebuild and retest on PRs that touch `branding/logo/`, `branding/plymouth/`, `branding/sddm/` or `desktop/firstrun/` (check `scripts/iso-inputs.sh` from #289 first; if it already covers them, nothing to do). After P6-4. `needs-human`.
- **Phase 5 carry-over, if still open when Phase 5 closes** (its report is the source; this plan doesn't repeat finished work):
  - **P5-W1** `release.yml` → `release-assets.sh`, the `utm` job, key files, `verify-release` job, `release-notes.sh` body. Exit check 6 needs it. `needs-human`.
  - **P5-W2** the aarch64 `utm-test` cell on the self-hosted Mac (#278 shipped the scripts, not the cell). Exit check 3 needs it. `needs-human`.
  - #288 (self-healing Podman machine) and #289 (ISO inputs, chain-failure summary): owner-gated workflow PRs.
  - Phase 5 exit check 2 (`install-test` case (a) `autoupdate=on`) and exit check 4 (`v0.5.0-rc.N`). If check 4 never ran, the first `v1.0.0-rc.1` run doubles as it.
  - Owner confirmation of the `zeeos-<ver>-aarch64.utm.zip` asset name (phase-5.md).
- **P6-R (owner):** when checks 1–5 are green and nightly-health is green, push `v1.0.0-rc.N` on reviewed `main` and run `release.yml` (exit check 6). Fixes found by the gate go into `rc.N+1`.
- **P6-G (owner):** open **Manual gate: v1.0.0-rc.N** with the P6-10 checklist, labels `manual-gate` and `decision`; run it (real Windows 11 PC with Secure Boot on and BitLocker fully decrypted before install (suspended is refused in v1.0, #356; ADR-0015): dual boot works and Windows Update still works; UTM on Apple Silicon: ISO install and the bundle; VirtualBox/VMware on Windows: x86_64 install; Rufus and Etcher USB boots); record the evidence; close it.
- **P6-T (owner):** tag `v1.0.0` (a final tag is a hard stop for autopilot, `release.yml` guard), run `release.yml`, publish. Phase 7 opens only after this (AUTOPILOT §8).
- **Milestone:** `Phase 6: Polish + v1.0` exists (#10 already sits in it); this plan's issues go into it.

## Lanes

```
Lane B (Codex):  P6-2 ─► P6-3 ──────────────┐
Lane A:  P6-1 ─► P6-4 ─► P6-W1 ─────────────┤
Lane E:  P6-1 ─► P6-5 ──────────────────────┤
Lane E:  P6-7 ──────────────────────────────┤
Lane A:  P6-6 ──────────────────────────────┤
Lane —:  P6-8 ─────────────────────► P6-9 ──┤
Lane —:  P6-10 ─────────────────────────────┤
Phase 5 carry-over: P5-W1, P5-W2 ───────────┴─► checks 1–5 on main ─► P6-R ─► P6-G ─► P6-T (v1.0.0)
```

Day one: P6-1, P6-6 and P6-10 (three Claude agents, staggered 5 minutes apart) plus P6-2 (Codex). P6-7, P6-8, then P6-4 and P6-5 (after ADR-0014 is accepted) take slots as they free up. P6-5 is the long pole (large 80).

## Carried over

- **#10** (branding) moved here from Phase 1. Its wallpapers shipped, the GRUB theme and Aurorae came later (#131), and the logo and Plymouth splash are P6-2.
- **First-run wizard calls `zee-layout`** (phase-3.md): P6-5.
- **plasma-setup branding** (#278 handoff: "Plasma Desktop" / "Powered by Fedora Linux"): fixed by the ADR-0014 os-release choice in P6-4; P6-3 themes what's left if plasma-setup reads a logo.
- **Phase 3 leftovers** #131, #136, #137 and #170 are closed; nothing carries over.
- **Phase 5 leftovers:** see the carry-over list above.
