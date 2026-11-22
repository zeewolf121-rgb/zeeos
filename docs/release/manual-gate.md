# Manual release gate (P6-10)

This file holds the checklist for MISSION §14, which the owner runs on real hardware before a v1.0 release
(phase-6.md, owner step P6-G). Agents prepare the checklist. Only the owner runs it, records the
evidence and closes the issue. Nothing here can be automated away, and no agent can mark a row as
passed.

## How to use it

1. Run the gate only after phase-6.md exit checks 1–6 are green for the rc commit. Check 6 is the
   `release.yml` run that publishes the rc assets.
2. Open the gate issue from the block between the `BEGIN`/`END` markers below:

   ```sh
   awk '/^<!-- BEGIN MANUAL GATE -->$/{f=1;next} /^<!-- END MANUAL GATE -->$/{f=0} f' \
     docs/release/manual-gate.md > /tmp/gate.md
   gh issue create --title "Manual gate: v1.0.0-rc.N" --label manual-gate --label decision \
     --body-file /tmp/gate.md
   ```

3. Fill in the **Result** column of every row with `PASS`, `FAIL`, `SKIP (<reason>)` or `BLOCKED (<issue>)`.
   Add the evidence as an issue comment that names the row ID, for example `W1-4`. Evidence can be a
   photo, a command transcript or a screenshot.
4. Every row marked **Gate: required** must be `PASS` before you tag `v1.0.0`. If a required row
   fails, the fix goes into `rc.N+1`, and the gate runs again on the new assets. Rows marked
   *best effort* or *optional* never block the release. Report their results in the release notes.

### Columns

- **Coverage:** `CI` means a named workflow already proves the behaviour in QEMU, so the manual row
  only confirms it on real hardware or a real app. `manual only` means no CI job covers it at all.
- **Evidence:** what to record. "Photo" means a phone photo of a screen that shows no command
  output, such as firmware menus, GRUB, MokManager or BitLocker recovery.
- On real hardware, the guest marker units (`ZEEOS_BRANDING_*`, `ZEEOS_SECUREBOOT` and the rest)
  write to the serial port and `/dev/console`, not to a terminal you can read. Use the commands
  listed in the rows instead. The image ships `mokutil`, `efibootmgr`, `cryptsetup` and
  `ntfsprogs` (`build/arch/*/packages.lock`).

## Known gaps to test, not to assume

These are open at the time of writing (2026-11-12; BitLocker items updated 2026-11-14 for #356). Re-check each one against the rc you are testing.

- **The interactive installer's safety modules are pending.** On `main`, the shipped
  `installer/calamares/settings.conf` runs neither `zee-preflight` (BitLocker, Fast Startup and
  dirty-NTFS refusal) nor `zee-summary` (the mandatory "I have a backup" box). Only the unattended
  CI sequence runs them. #343 tracks this. PR #346 wires both into the interactive sequence, and
  PR #349 (#348) builds the `zee-summary` plugin into the image. Row P-3 records whether the rc
  contains them. If it doesn't, every refusal row and the backup-box row is `FAIL`, not `SKIP`.
- **v1.0 ships the strict BitLocker preflight (owner decision 2026-11-12, #356, ADR-0015).**
  `zee-preflight` refuses any device it touches that is `bitlocker` **or** `bitlocker-suspended`
  (`BLOCKING` in `installer/modules/zee-preflight/preflight.py`), whatever the install mode. So
  v1.0 also refuses:
  - erasing a whole BitLocker disk;
  - installing alongside a **suspended** BitLocker volume into free space that Windows' own Disk
    Management made.

  Both refusals are the expected v1.0 behaviour, not gaps. The supported dual-boot path is "turn
  BitLocker off and wait for `Fully Decrypted`, then install" (row W1, MISSION §14,
  `docs/user/windows-pc.md`). A mode-aware preflight comes after v1.0 (#356).
- **The installer's BitLocker fix steps may still say "suspend".** On `main`, the `FIX_STEPS`
  text in `preflight.py` (shown for both `bitlocker` and `bitlocker-suspended`) tells the user to
  suspend BitLocker and install into the free space. Under the strict rule that path is refused
  again. W2-1 and W2-2 need the refusal to show the **decrypt** steps. If the rc still shows the
  suspend steps, those rows are `FAIL`.
- **The set of touched disks is unverified on multi-disk machines.** The #346 known issues say
  that preflight may run before Calamares fills the partition plan in globalstorage. If it does,
  every disk counts as touched, so BitLocker on disk 1 also refuses an erase install on disk 2.
  Row W2-5 tests this, and its result answers the open "touched" question in #356.
- **Under UTM, Secure Boot is off by design.** UTM's default aarch64 firmware has no enrolled keys
  (`vm/README.md`). The signed chain on aarch64 is proven only by the AAVMF CI cells.

<!-- BEGIN MANUAL GATE -->
## Manual gate: v1.0.0-rc.N

Checklist: `docs/release/manual-gate.md` (P6-10). MISSION §14. Owner-only. Fill in **Result** with
`PASS` / `FAIL` / `SKIP (<reason>)` / `BLOCKED (<issue>)`, and post evidence as comments that name the row ID.

### Artifacts under test

| Field | Value |
|---|---|
| Release tag and page URL | |
| Commit SHA the rc was built from | |
| `release.yml` run URL (verify-release job green) | |
| `zeeos-<ver>-x86_64.iso` SHA-256 (measured by you, see R-4) | |
| `zeeos-<ver>-aarch64.iso` SHA-256 | |
| `zeeos-<ver>-aarch64.utm.zip` SHA-256 | |
| `zeeos-root.pub` second line, compared against your offline copy | |

### CI preconditions (phase-6.md exit checks; link runs on the rc commit)

| ID | Check | Run URL | Result |
|---|---|---|---|
| C-1 | `boot-test.yml`: all four cells (x86_64/aarch64 × Secure Boot on/off) green, `ZEEOS_BRANDING_OK`, idle `ZEEOS_MEM` < 1.2 GB | | |
| C-2 | `install-test.yml`: erase, luks, alongside, refuse-bitlocker, refuse-hibernated green; case (a) prints `ZEEOS_BRANDING_OK` and `ZEEOS_FIRSTRUN_OK` | | |
| C-3 | `utm-test` cell green (`OEM_MARKERS`, `ZEEOS_HARDENING_OK … autoupdate=on`, `ZEEOS_BRANDING_OK`) | | |
| C-4 | `build-iso.yml` `secureboot-chain` jobs (x86_64 and aarch64) green, including the tamper test | | |
| C-5 | `lint.yml` and `security.yml` (secret scan and CVE scan) green on `main` | | |

### R. Release verification (security/VERIFY.md), on a clean folder per OS

Coverage for R-1…R-4: CI (`release.yml` verify-release). The manual rows check the user's path on
Windows and macOS. **Gate: required.**

| ID | Step | Expected | Evidence | Result |
|---|---|---|---|---|
| R-1 | Download the three images and the five files `SHA256SUMS`, `SHA256SUMS.minisig`, `zeeos-ci.pub`, `zeeos-ci.pub.minisig` and `zeeos-root.pub` from the release page into a new folder | All eight files present | `ls` / `dir` listing | |
| R-2 | Compare line 2 of `zeeos-root.pub` with your offline trusted copy | Byte-identical | "matches offline copy", with the date checked | |
| R-3 | `minisign -Vm zeeos-ci.pub -p zeeos-root.pub`, then `minisign -Vm SHA256SUMS -p zeeos-ci.pub`, on Windows (PowerShell) **and** macOS | Both report successful verification and exit 0 | Transcript per OS, with the minisign version | |
| R-4 | Windows: `Get-FileHash -Algorithm SHA256` for each image. macOS: `shasum -a 256` for each image | Every digest equals its `SHA256SUMS` line; copy them into "Artifacts under test" | Transcript per OS | |
| R-5 | Negative test: copy `SHA256SUMS` to a scratch folder with its `.minisig`, change one character, run `minisign -Vm` again | Verification **fails** with a non-zero exit | Transcript | |

### P. Preconditions in the live session (x86_64 USB, before any install)

| ID | Step | Expected | Evidence | Coverage | Gate | Result |
|---|---|---|---|---|---|---|
| P-1 | Boot the live USB (from U-1) and run `cat /etc/os-release` | `NAME`/`ID` as ADR-0014 decides; version matches the rc | Transcript | CI (boot-test) | required | |
| P-2 | `mokutil --sb-state` and `sudo dmesg \| grep -i 'secure boot'` | `SecureBoot enabled` on an SB-on machine | Transcript | CI (boot-test SB on, QEMU only) | required | |
| P-3 | `grep -n 'zee-preflight\|zee-summary' /etc/calamares/settings.conf` and `ls /usr/lib/calamares/modules/zee-summary/` | `zee-preflight` is the first exec job, `zee-summary` replaces `summary`, and `libcalamares_viewmodule_zee-summary.so` is present (#343, #346, #349) | Transcript | manual only (no CI job starts the interactive Calamares) | required | |
| P-4 | Start the installer, go to the summary page, then leave the backup box unchecked | **Install** stays disabled until "I have a backup" is checked. After going back and changing the layout, the box is cleared again | Photo of the disabled button and of the cleared box | manual only | required | |

### U. USB media (MISSION §14: Rufus and Etcher boot)

Use the x86_64 ISO on a Windows 11 host, then boot the test PC with Secure Boot **on**.

| ID | Step | Expected | Evidence | Coverage | Gate | Result |
|---|---|---|---|---|---|---|
| U-1 | Rufus (record the version), DD image mode | The stick boots to the ZeeOS GRUB menu and then the live desktop with SB on | Rufus version + mode; photo of GRUB and the live desktop | manual only | required | |
| U-2 | Rufus, ISO mode, if Rufus offers it | Boots, or fails cleanly. Record which, so `usb-media.md` can name the working mode | Photo | manual only | optional | |
| U-3 | Balena Etcher (record the version) with verification on | Etcher's verify passes, and the stick boots as in U-1 | Etcher version; photo | manual only | required | |
| U-4 | `dd` on macOS to `/dev/rdiskN` (usb-media.md) | Boots as in U-1 | Command transcript | manual only | optional | |

### W1. Windows 11 PC, dual boot, Secure Boot on (MISSION §14)

Machine: record the vendor, model, firmware version, and the Windows 11 edition and build (`winver`).
The PC must hold no irreplaceable data, and you need a full backup first.
This path uses a Windows volume that is **not** BitLocker-encrypted (turned off and fully decrypted,
`manage-bde -status C:` shows `Fully Decrypted`). The suspended-BitLocker variant is W2-2.

| ID | Step | Expected | Evidence | Coverage | Gate | Result |
|---|---|---|---|---|---|---|
| W1-1 | In Windows, as administrator: `bcdedit /enum firmware` and `manage-bde -status C:`. Turn Fast Startup off, shrink C: in Disk Management by ≥ 22 GiB, run `shutdown /s /t 0` | Windows Boot Manager is listed; C: is `Fully Decrypted` | `bcdedit /enum firmware` excerpt (before), `manage-bde` excerpt | manual only | required | |
| W1-2 | Boot the live USB. `sudo efibootmgr -v`. Mount the ESP read-only and run `sha256sum` on `EFI/Microsoft/Boot/bootmgfw.efi` and `EFI/Microsoft/Boot/BCD` | Hashes recorded | Transcript | CI (install-test alongside checks ESP and Windows files are unchanged) | required | |
| W1-3 | Install with *Install alongside* into the free space, no LUKS; check the backup box | Preflight passes, and the install finishes with no error | Photo of the partition page and the summary | CI (install-test alongside, unattended) | required | |
| W1-4 | Reboot without the USB | The GRUB menu shows ZeeOS (default, 5 s) and Windows. ZeeOS boots with SB on | Photo of GRUB; `mokutil --sb-state` in ZeeOS | CI (install-test, QEMU) | required | |
| W1-5 | In installed ZeeOS: `sudo efibootmgr -v`, `ls -l /var/lib/zeeos/esp-backup-*.tar`, the same `sha256sum` as in W1-2 | `ZeeOS` first in `BootOrder`, `Windows Boot Manager` still present, ESP backup tar exists, both Microsoft hashes unchanged | Transcript | CI (install-test alongside) | required | |
| W1-6 | Choose Windows in GRUB (SB on) | Windows starts, and files are intact. Note whether a BitLocker recovery prompt appeared (not expected on a decrypted volume) | Photo; `bcdedit /enum firmware` excerpt (after install) | manual only | required | |
| W1-7 | Windows Update: check for updates, install everything offered (including any cumulative or Secure Boot dbx/SBAT update), reboot as many times as asked | Windows Update reports success | Windows Update result: the KB numbers and the "Update history" status | manual only | required | |
| W1-8 | After W1-7: power off fully, power on without pressing the boot-menu key, and let the firmware follow its current `BootOrder`. Do **not** load firmware defaults or reset Secure Boot keys, because that can restore the old dbx and hide a revocation | ZeeOS still boots with SB on, so the Windows dbx/SBAT update did not revoke the shim. If Windows moved itself first in `BootOrder`, record it; that is a note, not a fail, if the ZeeOS entry still exists and boots from the firmware menu | `mokutil --sb-state`; `sudo efibootmgr -v`; `bcdedit /enum firmware` excerpt (after update) | manual only | required | |
| W1-9 | Boot Windows once more from GRUB | Windows still starts after its own update | Photo | manual only | required | |

### W2. BitLocker, Fast Startup and dirty NTFS (installer refusal)

Run these on the same PC before W1, or on a second one. Expected results assume the rc has P-3 = PASS.
For every refused row: after the refusal, reboot to Windows and check that it still starts and that
`bcdedit /enum firmware` is unchanged. A refusal must come **before any disk write**.

| ID | Step | Expected | Evidence | Coverage | Gate | Result |
|---|---|---|---|---|---|---|
| W2-1 | BitLocker **on** (protection active), free space made in Windows, *Install alongside* | Refused before any write; the message names the device and gives the decrypt steps (turn BitLocker off, wait for `Fully Decrypted`), not suspend steps | Photo of the refusal; Windows boots afterwards | CI (install-test refuse-bitlocker, unattended) | required | |
| W2-2 | BitLocker **suspended** (`manage-bde -status` shows "Protection Off", still encrypted), free space made in Windows, *Install alongside*: the MISSION §14 scenario and `windows-pc.md` section 2 | Refused in v1.0 (bitlocker-suspended is blocking; strict preflight per #356). PASS = refused before any write, with decrypt steps shown. An install that proceeds is FAIL. | Photo of the refusal; `manage-bde -status C:` excerpt; Windows boots afterwards | manual only | required | |
| W2-3 | Whole disk is BitLocker (no data you need), *Erase disk* | Refused in v1.0 (a BitLocker disk is refused even on erase). PASS = refused before any write. An erase that writes to any disk is FAIL. | Photo of the refusal; Windows boots afterwards | manual only | required | |
| W2-4 | Fast Startup **on**, shut down normally (so Windows hibernates), *Install alongside* | Refused (`ntfs-hibernated`), with steps to turn off Fast Startup | Photo | CI (install-test refuse-hibernated) | required | |
| W2-5 | Two disks: Windows + BitLocker on disk 1, empty disk 2, *Erase disk* on disk 2 | Under the strict rule, disk 1 counts as touched only if the plan reaches it. `preflight.touched` counts every device on each disk that globalstorage `partitions` names (new partitions map to their disk by name), so a plan on disk 2 only leaves disk 1 out: **install to disk 2 only, disk 1 untouched**. If the plan is empty when the first exec job runs, an entry has no device, or an entry maps to no known disk, every disk except the ZEEOS-AUTOINSTALL preset counts, so disk 1's BitLocker volume **refuses the install before any write**. A plan that uses anything on disk 1 (for example its existing ESP) also counts disk 1 and is refused. Which of the two happens is unverified (#346 known issues, #356). PASS = either outcome; record which one. Any write to disk 1 is FAIL | Photo; which outcome; `manage-bde -status` and `bcdedit /enum firmware` in Windows afterwards | manual only | required (no write to disk 1) | |
| W2-6 | Dirty NTFS, if you can reproduce it (for example, pull power during a Windows write) | Refused (`ntfs-dirty`), with `chkdsk /f` steps | Photo | CI (unit tests only) | optional | |

### X. x86_64 erase, LUKS and Secure Boot states

| ID | Step | Expected | Evidence | Coverage | Gate | Result |
|---|---|---|---|---|---|---|
| X-1 | PC or spare disk with no Windows: *Erase disk*, no LUKS | Installs; boots with SB on; `efibootmgr -v` shows `ZeeOS` → `\EFI\fedora\shimx64.efi` | Photo of GRUB; `efibootmgr -v` | CI (install-test erase) | required | |
| X-2 | *Erase disk* with LUKS2 | The Plymouth passphrase prompt appears at boot and unlocks; `lsblk -f` shows `crypto_LUKS`; `sudo cryptsetup luksDump <dev> \| head -3` shows `Version: 2` | Photo of the prompt; transcript | CI (install-test luks) | required | |
| X-3 | Secure Boot **off** in firmware: boot the USB and the installed system | Both boot; `mokutil --sb-state` shows `SecureBoot disabled` | Photo of the firmware setting; transcript | CI (boot-test SB off) | required | |
| X-4 | Turn Secure Boot back **on** without reinstalling | The installed system boots with SB on | `mokutil --sb-state` | manual only | required | |
| X-5 | MOK: create a key with the `openssl req …` command in `security/SECURE-BOOT.md` (the image has no akmods, so `kmodgenca` only works after `sudo dnf install akmods`), `sudo mokutil --import <key.der>`, reboot, enroll in MokManager, then `mokutil --list-enrolled`; afterwards `mokutil --delete` the same key and reboot | MokManager appears before GRUB, enrolment and removal both succeed, and SB stays on | Photo of MokManager; transcripts | manual only | required | |
| X-6 | Idle RAM after login on real hardware: `free -m` 2 minutes after the desktop settles | Used memory < 1.2 GB (MISSION §6) | Transcript | CI (boot-test `ZEEOS_MEM`, QEMU) | optional | |

### V. x86_64 virtual machines on Windows (MISSION §14)

Record the product, version and host Windows build for each one. Use EFI firmware and a ≥ 22 GiB disk,
following `docs/user/virtual-machines.md`.

| ID | Step | Expected | Evidence | Coverage | Gate | Result |
|---|---|---|---|---|---|---|
| V-1 | VirtualBox (version): new VM with EFI, *Erase disk* install | Live desktop and installed desktop reach the login screen (Wayland) | VM product/version; screenshot of the installed desktop | manual only | required (V-1 or V-2) | |
| V-2 | VMware Workstation or Player (version): same as V-1 | Same as V-1 | VM product/version; screenshot | manual only | required (V-1 or V-2) | |
| V-3 | Hyper-V Gen 2, SB template "Microsoft UEFI Certificate Authority" | Boots with SB on, installs | VM version; `mokutil --sb-state` | manual only | best effort | |

### A. Apple silicon via UTM (MISSION §14)

Record the Mac model, macOS version and UTM version.

| ID | Step | Expected | Evidence | Coverage | Gate | Result |
|---|---|---|---|---|---|---|
| A-1 | Bundle: unzip the verified `.utm.zip` and open the `.utm` folder in UTM.app | It imports with 4 vCPU, 4096 MiB, VirtIO disk, UEFI, TPM off | Screenshot of the VM settings | CI (utm-test boots the disk with UTM's firmware via QEMU, not UTM.app) | required | |
| A-2 | Start the bundle VM | Boots to plasma-setup with no default user and no password. Create a user, and the desktop appears | Screenshot of the wizard and of the desktop | CI (utm-test, up to the wizard) | required | |
| A-3 | In the bundle VM: `cat /etc/os-release`, `mokutil --sb-state`, network (`ping -c1 fedoraproject.org`), host↔guest clipboard | Correct os-release; `SecureBoot disabled` (expected under UTM); network and clipboard work | Transcript | manual only | required (clipboard: optional) | |
| A-4 | ISO: new UTM Linux VM (UEFI) with the aarch64 ISO, ≥ 22 GiB disk, interactive *Erase disk* install | Install finishes; the VM boots from its disk to the login screen | UTM version; screenshots | CI (install-test aarch64 erase, unattended) | required | |
| A-5 | The first-run wizard (ADR-0014), if the rc ships it: log in to a new user on A-2 or A-4 | The wizard runs once, applies layout/theme/accent/privacy, and can be re-run from System Settings | Screenshots | CI (install-test case (a) `ZEEOS_FIRSTRUN_OK`) | required if shipped | |

### M. Other hardware

| ID | Step | Expected | Evidence | Coverage | Gate | Result |
|---|---|---|---|---|---|---|
| M-1 | Intel Mac (record the model, and T2 yes/no): Option-key boot of the USB; for T2, record the Startup Security Utility setting needed | The live desktop starts; record whether SB-on boot works | Photo; Mac model; setting used | manual only | best effort | |
| M-2 | Intel Mac: *Erase disk* install on a disk you can lose | Boots from the Apple startup manager or GRUB; record which | Photo | manual only | best effort | |
| M-3 | aarch64 bare-metal hardware, if the owner has any (not Apple silicon; out of scope for v1, MISSION §2) | Live boot with SB on | Hardware model; `mokutil --sb-state` | manual only | optional (N/A if none) | |

### Sign-off

- [ ] Every **required** row is PASS, and every SKIP/BLOCKED row has a reason and an issue link
- [ ] W2-5 outcome recorded on #356 (installed to disk 2 only, or refused because every disk counted as touched)
- [ ] Best-effort and optional results copied into the release notes
- [ ] Owner closes this issue, then tags `v1.0.0` (phase-6.md P6-T)
<!-- END MANUAL GATE -->

## References

- MISSION §14, phase-6.md (exit checks, P6-G, P6-T), phase-5.md (UTM.app and USB stay manual)
- [security/VERIFY.md](../../security/VERIFY.md), [security/SECURE-BOOT.md](../../security/SECURE-BOOT.md)
- [installer/README.md](../../installer/README.md), `installer/modules/zee-preflight/README.md`
- [vm/README.md](../../vm/README.md) (UTM firmware and Secure Boot)
- User guides that this checklist mirrors: [docs/user/README.md](../user/README.md),
  `windows-pc.md`, `usb-media.md`, `apple-silicon-utm.md`, `virtual-machines.md`, `intel-mac.md`
- ADR-0003 (installer), ADR-0004 (boot chain), ADR-0007 (release signing), ADR-0014 (first-run wizard
  and OS identity), ADR-0015 (strict BitLocker preflight for v1.0, #356)
