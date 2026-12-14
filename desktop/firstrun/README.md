# First-run wizard (issue #329, P6-5, ADR-0014)

Owner: `desktop-shell`. Root-tree overlay, to be copied into the image by `build/` (P6-4, image-builder).

- `usr/bin/zee-firstrun`: bash driver. `zee-firstrun` shows the wizard; `--autostart` shows it only when
  `~/.config/zeeosrc` has no `[FirstRun] Done=true`, `rd.live.image` is not in `/proc/cmdline` and `WAYLAND_DISPLAY` is
  set; `--preset <file>` applies a preset with no UI and prints the markers below.
- `usr/share/zeeos/firstrun/Main.qml`: plain QtQuick Controls UI for the `qml` runtime. Pages: Welcome, Layout,
  Appearance, Privacy, Done. It only collects choices and PUTs a preset to the `file://` URL the driver passes last
  (`QML_XHR_ALLOW_FILE_WRITE=1`), then quits. English only, no compiled code.
- `etc/xdg/autostart/zeeos-firstrun.desktop` (login trigger) and `usr/share/applications/zeeos-firstrun.desktop`
  ("ZeeOS Setup" in the Settings category, the re-run entry).
- `selftest.sh`: offline self-test (fake `zee-layout`, `kwriteconfig6`, `kreadconfig6`, `plasma-apply-colorscheme`, `qml`).

## Preset and apply path

Lines `layout=windows|mac|hybrid`, `theme=light|dark|auto`, `accent=#rrggbb`, `privacy=default|strict`, plus
`skip=true` (the UI's Skip: applies nothing, sets the flag). Parsed with a whitelist, never sourced. Missing keys
default to hybrid, light, `#3d7ae0`, default. The UI path and `--preset` share `apply_preset`:

1. `zee-layout set <layout>` (no panel or keymap file is edited here).
2. light/dark: `kdeglobals [KDE] AutomaticLookAndFeel=false` and `plasma-apply-colorscheme ZeeOSLight|ZeeOSDark`.
   auto: `AutomaticLookAndFeel=true` (Plasma's day/night switch between `DefaultLightLookAndFeel` and
   `DefaultDarkLookAndFeel` from `etc/xdg/kdeglobals`), plus the fixed schedule below.
3. `plasma-apply-colorscheme --accent-color <#rrggbb>` after the scheme, since a scheme resets the accent.
4. Privacy (both presets): `PlasmaUserFeedback [Global] FeedbackLevel=0` and the fixed dark-light schedule (no
   geoclue): `kwinrc [NightColor] Mode=DarkLight`, `knighttimerc [General] Source=Times`, `[Times]
   SunriseStart=06:00:00`, `SunsetStart=18:00:00`, `TransitionDuration=1800`. `default`: `kactivitymanagerd-pluginsrc [Plugin-org.kde.ActivityManager.Resources.Scoring]
   what-to-remember=0`, `krunnerrc [General] historyBehavior=CompletionSuggestion`. `strict`: `what-to-remember=2`,
   `historyBehavior=Disabled`.
5. `zeeosrc [FirstRun] Done=true`, `Version=1`.

Every write uses `kwriteconfig6 --notify`, so running services reload at once (kactivitymanagerd, KRunner, KWin and
knighttimed all use KConfigWatcher).

### Schedule keys (checked against upstream v6.8.4 sources)

- kwin `src/plugins/nightlight/nightlightsettings.kcfg`: `[NightColor] Mode` accepts only `Constant|DarkLight`.
  `Mode=Times` is not valid in Plasma 6.8.
- knighttime `src/daemon/kdarklightsettings.kcfg`: `[General] Source=Location|Times`; `[Times] SunriseStart`,
  `SunsetStart` (Time), `TransitionDuration` (seconds). `kdarklightmanager.cpp` opens `knighttimerc` and reloads on
  KConfigWatcher changes. Its kwinrc migration only runs for `Mode=Times|Automatic|Location`, so `DarkLight` leaves
  this schedule alone.

## Markers (docs/phases/phase-6.md)

`ZEEOS_FIRSTRUN_CHECK`, then `ZEEOS_FIRSTRUN_OK layout= theme= accent= privacy=` read back from `zee-layout get` and
`kdeglobals`/the privacy keys (`privacy=custom` if the keys match neither preset), or
`ZEEOS_FIRSTRUN_FAIL <step>: <reason>` (steps: `preset`, `layout`, `theme`, `accent`, `privacy`, `done-flag`,
`readback`). A skip prints `ZEEOS_FIRSTRUN_OK skipped=true`.

## Not verified

- The self-test is not wired into any CI job: `tests/selftest.sh` and `.github/workflows/` are outside this scope.
- The key names (`FeedbackLevel`, `what-to-remember`, `historyBehavior`, `AutomaticLookAndFeel`) and
  `plasma-apply-colorscheme --accent-color` are from Plasma 6 as remembered, not checked on 6.8 in a guest. The
  schedule keys above were checked in source only, not in a guest.
- `Main.qml` has not been run under `qml`; `Qt.application.arguments` carrying the argument after `--`, and the file
  XHR PUT, are untested.
- Open ADR checks: a System Settings sidebar entry (the launcher entry is the floor), and that Plasma's auto switch
  changes colours without re-applying the LnF layout.
