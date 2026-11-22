# ADR-0014: First-run wizard and OS identity

- Status: Proposed
- Date: 2026-11-07
- Deciders: owner; architect (Claude); reviewer (independent model, ADR process)
- Refs: #325 (P6-1), docs/phases/phase-6.md ("Scope rules for this phase"), #278 (plasma-setup shows "Powered by Fedora Linux"), phase-3.md (the wizard calls `zee-layout`)
- Builds on: ADR-0001 (Fedora 44), ADR-0004 (Fedora-signed shim/GRUB, unchanged), ADR-0005 (Plasma 6 / KWin), ADR-0006 (name and logo reserved), ADR-0008 (closure lock), ADR-0009 (English only, Proposed; this ADR follows the owner decision it records), ADR-0011 (ZeeOS rebuilds of Fedora RPMs), ADR-0012 (hardening defaults)

## Context

Phase 6 needs a first-run wizard (layout mode, light/dark/auto, accent, privacy) and a ZeeOS identity in place of Fedora's. Facts on `main` (450cdb2):

- Two ways to get an installed system: **Calamares** (live ISO, both arches; its `users` module creates the first user) and the **oem disk** (`profiles="oem"`, the UTM bundle, aarch64 today). The oem disk ships `plasma-setup`, which runs before SDDM until `/etc/plasma-setup-done` exists and creates the first user. The live session (`rd.live.image`) has neither.
- The image ships `fedora-release-identity-basic`, so `/etc/os-release` says `NAME="Fedora Linux"`. plasma-setup shows "Powered by Fedora Linux" (#278). Fedora logos are already gone (`generic-logos`, P2-1).
- The phase rules: no compiled code for the wizard; the wizard calls `zee-layout set <mode>` and the stock `plasma-apply-*` tools and never edits panel or keymap files; `en_US` only; `desktop/firstrun/` holds the wizard; a `--preset <file>` mode prints `ZEEOS_FIRSTRUN_*`.
- ZeeOS already rebuilds Fedora RPMs reproducibly (`build/rpms/<name>/source.lock`, ADR-0011, ADR-0008 Decision 5).

## Options

### A. Wizard form

| Option | Calamares installs | oem/UTM disk | Compiled code | Verdict |
|---|---|---|---|---|
| A1. Calamares page | yes | **no** (no Calamares on the oem disk) | QML module possible | Fails the coverage rule on its own |
| A2. plasma-setup page | **no** (plasma-setup isn't on installed systems) | yes | plasma-setup pages are compiled in | Fails coverage and the no-C++ rule |
| A3. Standalone QML app on the `qml` runtime, started at a user's first graphical login | yes | yes | no | **Chosen** |

A3 also covers users created later (System Settings → Users), which A1 and A2 never see. Plain QML can't run processes, so the UI doesn't apply anything itself (Decision 2).

### B. OS identity

| Option | os-release | Upstream updates | Risk |
|---|---|---|---|
| B1. Keep `fedora-release-identity-basic` | `NAME="Fedora Linux"` | Fedora's | Misnames the product; Fedora's trademark guidelines don't let a remix present itself as Fedora; #278 stays |
| B2. `generic-release` as shipped | `NAME="Generic"`, `ID=generic` | Fedora's | Says "Generic" in plasma-setup, kinfocenter and GRUB entries; not the product |
| B3. Overlay `/usr/lib/os-release` on top of B1 or B2 | ZeeOS | Overwritten by the owning RPM on every update; `rpm -V` fails | Silent revert after `dnf5-automatic` (ADR-0012) |
| B4. `zeeos-release`: a ZeeOS rebuild of Fedora's `generic-release` with only the identity strings changed | ZeeOS | Ours, pinned (ADR-0008); one rebuild per Fedora release | One more rebuilt RPM; **chosen** |

## Decision

### 1. Form: a QML app on the `qml` runtime, with a bash driver

- `desktop/firstrun/` ships `zee-firstrun` (bash, the driver) and `firstrun/Main.qml` plus pages (QtQuick Controls; Kirigami if it's already in the closure, so nothing new is pulled in for styling).
- The UI runs under the `qml` runtime from `qt6-qtdeclarative`. P6-4 confirms the binary name and owning sub-package with `dnf repoquery --whatprovides '/usr/bin/qml*'` on both arches. If it only lives in a `-devel` package, that's a flip trigger, not a workaround.
- **The UI only collects choices.** On "Finish" it writes a preset file (format below) to a path the driver passes in, using `XMLHttpRequest` PUT to a `file://` URL with `QML_XHR_ALLOW_FILE_WRITE=1` set by the driver. Then it quits. The driver applies that file through the same function `--preset <file>` uses. So the UI and the unattended test mode share one apply path by construction.
- Preset format (shell-sourceable `key=value`, no code; the driver parses it with a whitelist and never `source`s it):
  ```
  layout=windows|mac|hybrid
  theme=light|dark|auto
  accent=#rrggbb
  privacy=default|strict
  ```
- The driver applies: `zee-layout set <layout>`; `plasma-apply-colorscheme` for light/dark (ZeeOS's light and dark schemes, P6-5 names them) and the auto setup in Decision 4; the accent with `plasma-apply-colorscheme --accent-color <#rrggbb>`; the privacy keys in Decision 3 with `kwriteconfig6`. It edits no panel or keymap file itself. Then it reads back (`zee-layout get`, `kreadconfig6` on `kdeglobals`) and, in `--preset` mode, prints the `ZEEOS_FIRSTRUN_*` markers from phase-6.md.
- **No root.** The wizard writes only the user's `~/.config`. No `pkexec`, no system files. Anything system-wide stays an image default (P6-4) or an ADR-0012 setting.
- Pages: Welcome → Layout mode → Appearance (light/dark/auto, accent) → Privacy → Done. No language page (ADR-0009), no user/network/timezone pages (Calamares and plasma-setup already did those).

### 2. When it runs

- **Trigger:** `/etc/xdg/autostart/zeeos-firstrun.desktop` runs `zee-firstrun --autostart` at every graphical login. The driver exits at once unless all hold:
  1. `~/.config/zeeosrc` has no `[FirstRun] Done=true`;
  2. not a live session: `rd.live.image` is not in `/proc/cmdline` (same test plasma-setup uses);
  3. a Wayland session (`WAYLAND_DISPLAY` set).
- So it runs once per new user, on both the Calamares and oem paths, after plasma-setup on the oem disk, and never in the live session.
- **Done flag:** the driver writes `Done=true` (and `Version=1`) to `[FirstRun]` in `~/.config/zeeosrc` after the apply succeeds, and also when the user picks "Skip" (Skip applies nothing). Closing the window without either leaves the flag unset, so it comes back next login. A later wizard version may bump `Version` to show only new pages.
- **Re-run:** `zee-firstrun` (no flag) ignores the done flag. It's listed as "ZeeOS Setup" in the launcher's Settings category. A System Settings entry is added if Plasma 6.8 supports an external-app `.desktop` there without a compiled KCM; P6-5 checks. The launcher entry is the floor.
- `--preset <file>` never shows UI, ignores the live check (the harness runs it on installed/oem systems only, test preset), and sets the done flag so the autostart doesn't fire after it.

### 3. Privacy items and defaults

ZeeOS sends nothing by default. The page states that and offers per-user switches. `privacy=default` and `privacy=strict` are the two named presets the marker reports; any manual change reports `custom`.

| Item | What it sets (per user) | `default` | `strict` |
|---|---|---|---|
| KDE user feedback (KUserFeedback) | Plasma's feedback level | **Off** (Plasma's default) | Off |
| Location for automatic Night Light / auto theme | Night Light mode: fixed times vs automatic location (geoclue) | **Off** (fixed times) | Off |
| Remember recently used files and apps | Activity manager history (`kactivitymanagerd-pluginsrc`) and recent documents | **On** | Off |
| Show file and app suggestions from history in search | KRunner history | **On** | Off |

Not on this page, by design: automatic security updates (an ADR-0012 system default, shown as a one-line note with a pointer to Discover/System Settings), firewall and SELinux (ADR-0012), crash reports (DrKonqi already asks before every send). P6-5 names the exact `kwriteconfig6` keys and tests them with the fake `kwriteconfig6`.

### 4. Light, dark and auto

- `light` and `dark` set the colour scheme (`plasma-apply-colorscheme`), not a Look-and-Feel package. The LnF belongs to `zee-layout` (it carries the panel layout), so switching theme never resets the layout.
- `auto` uses Plasma's built-in day/night appearance switching (Plasma 6.5+, same schedule as Night Light) with ZeeOS's light and dark schemes, on the **fixed-times** schedule unless the user turned location on (Decision 3). GTK3 (`kde-gtk-config`) and libadwaita apps (portal `color-scheme`) follow already.
- P6-5 must show that Plasma 6.8's switch changes colours without re-applying the LnF layout. If it can't, the fallback is a per-user systemd timer calling `plasma-apply-colorscheme` at the Night Light times, still without C++ and without root. The marker reports `theme=auto` either way.
- Accent: default `#3D7AE0` (the ZeeOS accent, P6-3), user-pickable; GTK follows via the portal.

### 5. OS identity: `zeeos-release`

- New ZeeOS rebuild `build/rpms/zeeos-release/` (ADR-0011 pipeline, `source.lock`), from Fedora 44's `generic-release` SRPM. Spec delta: `Name: zeeos-release`, the os-release and `system-release` strings, `Obsoletes`/`Conflicts` as needed so dnf can't pull `fedora-release-identity-*` back. **Keep** `generic-release`'s `Provides` (`system-release`, `system-release(44)`, `system-release(releasever)`, `base-module(platform:f44)`), its systemd preset files and its file list; P6-4 diffs `rpm -qlp`, `rpm -qp --provides` and the preset files against `fedora-release-common` and records any difference in the PR. The presets matter: ADR-0012's firewalld, and the SDDM/plasma-setup enables, must come out the same.
- `/usr/lib/os-release` (`/etc/os-release` stays the symlink):
  ```
  NAME="ZeeOS"
  ID=zeeos
  ID_LIKE=fedora
  VERSION="1.0"
  VERSION_ID=1.0
  PRETTY_NAME="ZeeOS 1.0"
  PLATFORM_ID="platform:f44"
  ANSI_COLOR="0;38;2;61;122;224"
  LOGO=zeeos
  HOME_URL="https://github.com/zeewolf121-rgb/zeeos"
  BUG_REPORT_URL="https://github.com/zeewolf121-rgb/zeeos/issues"
  ```
  `HOME_URL`/`BUG_REPORT_URL` are the repo until the owner names a site. `LOGO=zeeos` matches `/usr/share/icons/hicolor/scalable/apps/zeeos.svg` (phase-6.md asset paths). The word "Fedora" appears only as the technical `ID_LIKE=fedora`, no Fedora marks.
- `$releasever` stays `44`: dnf5 takes it from `system-release(releasever)`, not `VERSION_ID`, so `fedora-repos`, `fedora-gpg-keys` and the closure lock (ADR-0008) are unaffected. P6-4 proves it with `dnf5 --installroot … repoquery` resolving `releasever=44` in the image.
- Replace `fedora-release-identity-basic` with `zeeos-release` in `build/common/packages.xml` and both arch `<packages type="bootstrap">`; refresh both locks through `pin-packages -f build_rpms=true` (ADR-0011 rule; a plain refresh fails closed).
- P6-4 also sets `/etc/xdg/kcm-about-distrorc` (`Name=ZeeOS`, `LogoPath`, `Website`) so kinfocenter matches. If plasma-setup still shows Fedora text after the os-release change, P6-3 themes what's left (phase-6.md "Carried over").

### 6. Boot chain (both arches)

- **Unchanged:** Fedora-signed shim → GRUB → kernel (ADR-0004) on x86_64 and aarch64. No new EFI binary, no MOK, no custom kernel.
- **Plymouth and the initramfs:** the ZeeOS Plymouth theme lives in the initramfs. On both arches Fedora's shim/GRUB chain verifies GRUB and the kernel, not the initramfs, so rebuilding it changes no signature and needs no key. The rebuild happens in three places, all through existing dracut runs: live (kiwi runs dracut after `config.sh`, so `plymouth-set-default-theme zeeos` goes in `config.sh` before that), Calamares installs (the existing `dracut` step in the module sequence), and the oem disk (kiwi's oem dracut with `dracut-kiwi-oem-repart`). `dracut-config-generic` (no host-only) stays, so one initramfs boots QEMU, UTM and real hardware.
- **Graphics:** Plymouth needs a DRM device: simpledrm on UEFI GOP (x86_64 OVMF and PCs; aarch64 AAVMF/UTM) and virtio-gpu in VMs. Without one it falls back to text mode, and boot continues. No arch-specific Plymouth code; if one arch needs a package, it goes in `build/arch/<arch>/` (hard rule 4).
- **Serial markers:** `rhgb quiet splash` is added to the cmdline for the graphical console; the serial console stays **last** (`console=tty0 console=ttyS0,115200` / `console=ttyAMA0,115200`), so `/dev/console` and the markers still reach the harness. P6-4 must show a green `boot-test` on both arches with the new cmdline; if `quiet` hides something the harness needs, the test presets drop `quiet`, not the release image.
- GRUB entry titles come from os-release, so they read "ZeeOS" after Decision 5. Windows Boot Manager and the ESP are untouched (no `installer-disk` code in this ADR).

## Consequences

- P6-5 builds `desktop/firstrun/` to Decisions 1–4; P6-4 builds `zeeos-release`, wires Plymouth/SDDM/the wizard and refreshes both locks; P6-6/P6-7 keep the marker protocol unchanged.
- One more rebuilt RPM to carry: every Fedora release bump (e.g. 45) needs a `zeeos-release` rebuild before the lock refresh. Small spec, same pipeline as Calamares and SDDM.
- `ID=zeeos`: scripts that test `ID=fedora` only (not `ID_LIKE`) stop matching. Nothing in the current closure is known to; P6-4 greps the image's `/usr` for `ID=fedora`/`"fedora"` checks against os-release and lists hits.
- Users created after first install also get the wizard once, which is wanted.
- The wizard is per user and rootless, so it can't change system privacy settings; those stay image defaults set in ADRs.

## What would flip this decision

- The `qml` runtime is only in a `-devel` package, or plain QML + file XHR can't hand the preset to the driver on Plasma 6.8 → new `decision` issue (a packaged QML runner or a small compiled helper), not a workaround.
- Plasma ships a supported per-user first-login hook that covers both Calamares and oem systems without C++ → reconsider the autostart trigger.
- A shipped package misbehaves with `ID=zeeos` or `VERSION_ID=1.0` → set `VERSION_ID=44` with `IMAGE_VERSION=1.0`, or fix the package, decided in a new ADR.
- Fedora publishes a remix identity package that allows a custom name without a rebuild → drop `zeeos-release` for it.
- Plymouth breaks the serial markers or boot on either arch and the test-preset fallback doesn't fix it → ship without a splash for v1.0 and keep the theme for later.
