# First-run wizard

**Status: upcoming.** The ZeeOS first-run wizard is Phase 6 work (P6-5) and is not in the images
yet. Its form and behaviour are not decided: the decision record for it, ADR-0014, has not been
written. This page describes the planned scope only, so you know what to expect when it ships.
Nothing here describes a page that exists today.

## What is in the images today

- **Installed ZeeOS (ISO install).** The Calamares installer creates your user during install.
  Whether KDE's `plasma-setup` also runs after the first login of an installed system is not
  verified in this repository.
- **UTM bundle (`zeeos-<ver>-aarch64.utm.zip`).** The disk has no user until KDE's `plasma-setup`
  runs on first boot. That is the stock KDE setup, not a ZeeOS wizard. See
  [apple-silicon-utm.md](apple-silicon-utm.md).

## Planned scope

From MISSION §4, and the Phase 6 plan (P6-5), the wizard is planned to offer these choices:

- **Layout mode:** Windows, Mac or Hybrid (the default), which can be changed later in Settings.
  The wizard calls `zee-layout` to apply it.
- **Theme:** light, dark or automatic.
- **Accent colour.**
- **Privacy:** the items and their defaults are part of ADR-0014, which is not written yet.

The wizard is planned to run once, at the first graphical login of each new user, never in the live
session. It is planned to be re-runnable from System Settings. The English-only language scope
(ADR-0009) applies, so there is no language page.

When the wizard ships, this page will be updated with the real steps and screenshots taken from CI
artifacts.
