# Idle RAM investigation (#330, "measure, then decide")

Owner: image-builder. Evidence: boot-test run 42425979261 (main, 2026-11-07) and its small `boot-*` artifacts (serial.log).
No code change: no image-builder-owned trim is both safe and large enough to matter (see below).

## What ZEEOS_MEM measures
- Source: `desktop/live/overlay/usr/libexec/zeeos-theme-check` (line ~102), run by `zeeos-theme-check.service` after
  `ZEEOS_DESKTOP_READY`. It reads `/proc/meminfo`: `used_kb = MemTotal - MemAvailable`. Nothing else.
- Sampled once, right at desktop-ready, before the light/dark/layout checks. That is the first moment the session is up:
  Plasma is still warming caches, the first-login services are starting, and nothing has settled.
- `MemAvailable` already treats reclaimable page cache (incl. squashfs pages) as available, so the cache is not the inflation.
  What is counted as used and is not reclaimable: anon memory of all daemons/Plasma, kernel slab/stack, and **Shmem**.
  In the live session Shmem includes the writable overlay (tmpfs/RAM-backed upper layer of the dracut-live overlay: journal,
  `~/.cache`, shader caches, /var, /tmp) and `/run`. An installed system writes these to disk, so they cost no RAM there.
- Kernel cmdline has no `rd.live.ram`, so the ISO is NOT copied into RAM (that would be ~1 GB; it is not the cause).
- The metric cannot split these parts: meminfo is reduced to three numbers.

## Numbers (run 42425979261, 4 GiB guests, ISO live boot)
| cell | total_kb | available_kb | used_kb | used MiB |
|---|---|---|---|---|
| x86_64 sb-on | 3952712 | 2795100 | 1157612 | 1131 |
| x86_64 sb-off | 3989436 | 2773768 | 1215668 | 1187 |
| aarch64 sb-on | 3971248 | 2475296 | 1495952 | 1461 |
| aarch64 sb-off | 3977356 | 2494828 | 1482528 | 1448 |
Threshold (P6-6) is 1.2 GB = 1228800 KB if read as MiB*1024 (1200 MiB), or 1200000 KB if decimal. x86_64 sb-off is within
~13 MB (1%) of 1200 MiB: flaky. aarch64 is ~250-300 MiB over.
- Installed-system numbers: none exist. `vm/install-test.sh` does not run the theme-check unit by default
  (`PHASE6_PRESET=1` is opt-in and the autoinstall preset keys are not accepted yet), and run 42421326057 printed no ZEEOS_MEM.
  So "live vs installed" cannot be quantified from logs today. Estimate: installed saves the overlay tmpfs content, likely
  tens to ~150 MB, but this is an inference, not a measurement.
- Both arches ship the same package set (the lock files differ only in bootloader and oem-repart packages), so the ~340 MiB
  aarch64-vs-x86_64 gap is not a package or service difference. Candidates are platform: Mesa software rendering
  (llvmpipe) on a virtio-gpu aarch64 guest, kernel/arm64 structures, 64 MiB CMA reserved, and run cost. Not measurable here.
  Note: the aarch64 sb-on `accel` artifact file says `hvf` and x86_64 says `kvm`, which looks wrong for a GitHub runner
  (arm runner should be kvm); vm-integrator should check what the file records.

## Idle consumers inferred (system units started before desktop-ready, aarch64 serial log)
Units seen: systemd-oomd, systemd-userdbd, systemd-homed, firewalld, avahi-daemon, NetworkManager (+dispatcher), polkit,
accounts-daemon, upower, sddm, powerdevil helpers, fstrim/raid-check timers.
Not present at all (good): ModemManager daemon (only -glib), PackageKit daemon (only PackageKit-Qt6), Discover, abrt,
tracker, cups daemon (only cups-libs), akonadi, dnfdragora, zram-generator, fwupd, bluez daemon, kdeconnect.
| candidate | est. RSS | owner | verdict |
|---|---|---|---|
| Plasma session (plasmashell, kwin_wayland, kded6, xdg-desktop-portal-*, krunner, baloo_file if autostarted) | 600-900 MB total, the bulk | desktop-shell | real use, not trimmable by image |
| baloo (kf6-baloo, hard dep of plasma-desktop) | 20-60 MB while indexing a fresh home | desktop-shell (`/etc/xdg/baloofilerc` Indexing-Enabled=false is in desktop/live/overlay/etc/xdg) | best single trim; not in build/ |
| firewalld (python) | 40-60 MB | ADR-0012 requires it | keep |
| geoclue2 (installed, demand-started) | 0 at idle | - | none |
| systemd-homed | ~5-8 MB | image-builder | safe to mask but negligible |
| avahi-daemon | ~3-5 MB | image-builder | negligible; also removes an mDNS listener |
| systemd-oomd, userdbd, accounts-daemon, upower | ~3-10 MB each | - | keep (oomd useful) |
| live overlay tmpfs content (Shmem) | est. 50-150 MB, live-only | - | metric issue, not a trim |
Sum of image-builder-owned safe masks (homed + avahi): about 10 MB, <1% of 1460 MiB. Not worth a PR and would not move
any cell across the line. No PR opened; check untouched.

## Recommendation
1. Fix the metric first (do not weaken the check): make the guest report what it counts, then decide the threshold on data.
   Follow-up for desktop-shell (`zeeos-theme-check`): add `shmem_kb`, `cached_kb`, `slab_kb`, `anon_kb` (AnonPages) to the
   ZEEOS_MEM line and a top-10 RSS `ps` list into the serial log. Then define the gate on `anon + slab + (Shmem not from the
   live overlay)` or run the gate on the installed-system path (install-test with the check unit) where there is no RAM overlay.
   Also sample after a settle delay (e.g. 60 s after desktop-ready) rather than at the first instant.
2. Trim in desktop/ (desktop-shell): disable baloo indexing in the default Plasma config; audit autostart entries on the
   running session (the numbers above need per-process data; none exists today).
3. Image-builder trims are optional and tiny (mask systemd-homed, avahi-daemon in build/common/config.sh); can be added
   later with the others, not as a fix for this gate.
4. Decision for the owner: gate at 1.2 GB on the live ISO is not achievable on aarch64 by service trimming alone. Either
   (a) gate the installed system for P6-6 and keep the live number report-only, or (b) raise the live threshold per arch
   after item 1 shows the breakdown. Not decided here.
