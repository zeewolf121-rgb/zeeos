# Changelog

All notable changes to ZeeOS. Each release section is what `scripts/release-notes.sh` puts in the
GitHub release notes, under the download verification steps.

## v1.0.0

The first ZeeOS release: a Fedora 44-based Linux distribution with an original hybrid desktop on
KDE Plasma 6 (Wayland only), shipped as signed hybrid ISOs for x86_64 and aarch64 and as a UTM bundle
for Apple Silicon Macs.

### Desktop

- Three desktop layouts, Windows, Mac and Hybrid (the default), with matching keyboard shortcuts.
  Switch any time with `zee-layout` or in System Settings (#140, #153).
- Snap-layout picker and a tiling toggle for KWin (#139), with blur and motion effects (#157).
- Light and dark themes that also style GTK3, GTK4 and libadwaita apps, an accent colour, and
  Quick Settings theme switching (#99, #114, #224).
- First-run wizard on each user's first login: pick the layout, light/dark/auto theme, accent colour
  and privacy settings. Re-run it from System Settings (#354).
- Everyday apps out of the box: Firefox, Dolphin, KWrite, Okular, Gwenview, Spectacle, Ark,
  KCalc and System Monitor. Discover installs Flatpak apps from Flathub (#365).
- The on-screen keyboard is installed but off by default. Turn it on in System Settings >
  Keyboard > Virtual Keyboard (#336).

### Branding

- Original ZeeOS logo, wallpapers, boot-menu (GRUB) theme, window decorations and login screen
  (#115, #189, #269, #375, #379). The OS identifies itself as ZeeOS (`/etc/os-release`, About this
  System) (#383, #387).
- The ZeeOS boot splash ships with the system but is not shown at boot yet (#381).

### Installer

- Calamares installer with ZeeOS branding, launched from the live session (#240, #247).
- Dual boot next to Windows with safety checks: the installer refuses BitLocker-encrypted,
  hibernated or unclean NTFS volumes and says how to fix them (#256, #361), backs up the EFI system
  partition before any bootloader change (#191), shows every planned disk change and asks you to
  confirm a backup (#244), and keeps Windows in the boot menu (#245).
- Full-disk encryption (LUKS) with a passphrase at boot (#260).

### Security

- Secure Boot on x86_64 and aarch64 through Fedora's signed shim and kernel (#124).
- Hardened defaults: firewall on, automatic security updates with dnf5-automatic, and a boot-time
  hardening check (#285, #286).
- Signed releases: every ISO and bundle comes with SHA-256 sums and minisign signatures. See
  "Verify your download" above (#281, #302).

### Platforms

- x86_64 PCs (UEFI, Secure Boot on or off) and aarch64 (UEFI). Apple Silicon Macs run ZeeOS in UTM,
  from the ISO or the ready-made `.utm.zip` bundle (#310, #313).
- Idle memory use of the live desktop is checked on every build against a 1.2 GB limit (#336).

### Known limitations

- The boot splash is installed but disabled at boot (#381).
- English (`en_US`) only.
- Fully unattended UTM first boot from a seed disk is not wired yet (#347).
