#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Offline self-test for desktop/firstrun/usr/bin/zee-firstrun (P6-5): fake zee-layout, kwriteconfig6,
# kreadconfig6, plasma-apply-colorscheme and qml on PATH, backed by a file tree under $tmp/cfg.
# shellcheck disable=SC2015,SC2016,SC2086  # A && B || fail is the test idiom; fake bodies and env-prefix words are literal
set -euo pipefail
cd "$(dirname "$0")/../.."
drv=desktop/firstrun/usr/bin/zee-firstrun
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
fail() { echo "FAIL: $*" >&2; exit 1; }

bin=$tmp/bin; mkdir -p "$bin"
# Fake config store: $CFG/<file>/<group>/<key> holds the value. Fakes log every call to $CFG/calls.
cat > "$bin/kwriteconfig6" <<'EOF'
#!/bin/bash
f=; g=; k=; v=; n=0
while [ $# -gt 0 ]; do
    case $1 in --file) f=$2; shift 2;; --group) g=$2; shift 2;; --key) k=$2; shift 2;; --type) shift 2;; --notify) n=1; shift;; *) v=$1; shift;; esac
done
[ -z "${FAKE_FAIL_WRITE:-}" ] || [ "$k" != "$FAKE_FAIL_WRITE" ] || exit 1
[ "$n" = 1 ] || echo "$f/$g/$k" >> "$CFG/nonotify"
mkdir -p "$CFG/$f/$g"; printf '%s' "$v" > "$CFG/$f/$g/$k"; echo "kwriteconfig6 $f/$g/$k=$v" >> "$CFG/calls"
EOF
cat > "$bin/kreadconfig6" <<'EOF'
#!/bin/bash
f=; g=; k=; d=
while [ $# -gt 0 ]; do
    case $1 in --file) f=$2; shift 2;; --group) g=$2; shift 2;; --key) k=$2; shift 2;; --default) d=$2; shift 2;; *) shift;; esac
done
if [ -f "$CFG/$f/$g/$k" ]; then cat "$CFG/$f/$g/$k"; echo; else echo "$d"; fi
EOF
cat > "$bin/zee-layout" <<'EOF'
#!/bin/bash
echo "zee-layout $*" >> "$CFG/calls"
case $1 in
    set) [ -z "${FAKE_FAIL_LAYOUT:-}" ] || exit 1
         mkdir -p "$CFG/zeeosrc/Layout"; printf '%s' "$2" > "$CFG/zeeosrc/Layout/Mode";;
    get) if [ -f "$CFG/zeeosrc/Layout/Mode" ]; then cat "$CFG/zeeosrc/Layout/Mode"; echo; else echo hybrid; fi;;
esac
EOF
# plasma-apply-colorscheme: a scheme name sets ColorScheme and resets the accent (like Plasma); --accent-color sets it.
cat > "$bin/plasma-apply-colorscheme" <<'EOF'
#!/bin/bash
echo "plasma-apply-colorscheme $*" >> "$CFG/calls"
mkdir -p "$CFG/kdeglobals/General"
if [ "$1" = --accent-color ]; then
    h=${2#\#}; printf '%d,%d,%d' "0x${h:0:2}" "0x${h:2:2}" "0x${h:4:2}" > "$CFG/kdeglobals/General/AccentColor"
else
    printf '%s' "$1" > "$CFG/kdeglobals/General/ColorScheme"; rm -f "$CFG/kdeglobals/General/AccentColor"
fi
EOF
# qml: stands in for the UI; writes $FAKE_QML_PRESET to the file:// URL it gets last (what Main.qml does).
cat > "$bin/qml" <<'EOF'
#!/bin/bash
echo "qml $1 QML_XHR_ALLOW_FILE_WRITE=${QML_XHR_ALLOW_FILE_WRITE:-}" >> "$CFG/calls"
[ -n "${FAKE_QML_PRESET:-}" ] || exit 0
out=${*: -1}; out=${out#file://}
printf '%b' "$FAKE_QML_PRESET" > "$out"
EOF
chmod +x "$bin"/*

# run <args...>: fresh state unless KEEP=1; stdout+stderr in $out, status in $rc.
newstate() { export CFG=$tmp/cfg; rm -rf "$CFG"; mkdir -p "$CFG"; : > "$CFG/calls"; }
run() { rc=0; out=$(PATH=$bin:$PATH HOME=$tmp/home XDG_RUNTIME_DIR=$tmp ZEEOS_FIRSTRUN_QML_DIR=/q bash "$drv" "$@" 2>&1) || rc=$?; }
calls() { cat "$CFG/calls"; }
has() { grep -qxF -- "$1" <<<"$(calls)" || fail "missing call '$1' in: $(calls)"; }
hasnt() { ! grep -qF -- "$1" <<<"$(calls)" || fail "unexpected call '$1' in: $(calls)"; }
cfgv() { cat "$CFG/$1" 2>/dev/null || true; }
preset() { printf '%b' "$1" > "$tmp/preset"; }
expect_marker() {
    [ "$rc" = 0 ] || fail "exit $rc: $out"
    [ "$out" = "$(printf 'ZEEOS_FIRSTRUN_CHECK\n%s' "$1")" ] || fail "got '$out', want '$1'"
}
expect_fail() {
    [ "$rc" != 0 ] || fail "exit 0: $out"
    grep -q '^ZEEOS_FIRSTRUN_FAIL '"$1" <<<"$out" || fail "no FAIL '$1' in: $out"
    ! grep -q '^ZEEOS_FIRSTRUN_OK' <<<"$out" || fail "OK line present: $out"
}

# sched_check: the real 6.8.4 keys. kwin Mode must be one of its kcfg choices (never Times); the fixed
# location-free schedule lives in knighttimerc (Source=Times plus Times group).
sched_check() {
    local m; m=$(cfgv kwinrc/NightColor/Mode)
    case $m in Constant | DarkLight) ;; *) fail "kwinrc NightColor/Mode '$m' is not a 6.8.4 choice" ;; esac
    [ "$m" = DarkLight ] || fail "Night Light must follow the dark-light schedule, got $m"
    [ "$(cfgv knighttimerc/General/Source)" = Times ] || fail "knighttimerc Source"
    [ "$(cfgv knighttimerc/Times/SunriseStart)" = 06:00:00 ] || fail "SunriseStart"
    [ "$(cfgv knighttimerc/Times/SunsetStart)" = 18:00:00 ] || fail "SunsetStart"
    [ "$(cfgv knighttimerc/Times/TransitionDuration)" = 1800 ] || fail "TransitionDuration"
    ! grep -rq 'Latitude\|Longitude\|Automatic' "$CFG/knighttimerc" 2>/dev/null || fail "location keys written"
}

# 1. Full preset, exact marker the harness parses; every tool called as ADR-0014 says.
newstate
preset 'layout=mac\ntheme=dark\naccent=#D6455D\nprivacy=strict\n'
run --preset "$tmp/preset"
expect_marker 'ZEEOS_FIRSTRUN_OK layout=mac theme=dark accent=#d6455d privacy=strict'
has 'zee-layout set mac'
has 'plasma-apply-colorscheme ZeeOSDark'
has 'plasma-apply-colorscheme --accent-color #d6455d'
has 'kwriteconfig6 kdeglobals/KDE/AutomaticLookAndFeel=false'
[ "$(cfgv zeeosrc/FirstRun/Done)" = true ] && [ "$(cfgv zeeosrc/FirstRun/Version)" = 1 ] || fail "done flag/version"
[ "$(cfgv kactivitymanagerd-pluginsrc/Plugin-org.kde.ActivityManager.Resources.Scoring/what-to-remember)" = 2 ] || fail "strict history"
[ "$(cfgv krunnerrc/General/historyBehavior)" = Disabled ] || fail "strict krunner"
[ "$(cfgv PlasmaUserFeedback/Global/FeedbackLevel)" = 0 ] || fail "feedback level"
sched_check
# Every write notifies running services (kactivitymanagerd reloads via KConfigWatcher on --notify).
[ ! -s "$CFG/nonotify" ] || fail "writes without --notify: $(cat "$CFG/nonotify")"
[ -s "$CFG/calls" ] && grep -q 'kactivitymanagerd-pluginsrc/' "$CFG/calls" || fail "no activity-history write"
# Scheme before accent (a scheme resets the accent).
[ "$(grep -n 'ZeeOSDark' "$CFG/calls" | cut -d: -f1)" -lt "$(grep -n -- '--accent-color' "$CFG/calls" | cut -d: -f1)" ] || fail "accent applied before scheme"
# The wizard never edits panel or keymap files itself.
hasnt kglobalshortcutsrc; hasnt kxkbrc; hasnt plasmashellrc

# 2. Each layout and privacy default, light theme, default accent when absent.
for l in windows mac hybrid; do
    newstate; preset "layout=$l\ntheme=light\nprivacy=default\n"; run --preset "$tmp/preset"
    expect_marker "ZEEOS_FIRSTRUN_OK layout=$l theme=light accent=#3d7ae0 privacy=default"
    has "zee-layout set $l"
done
[ "$(cfgv krunnerrc/General/historyBehavior)" = CompletionSuggestion ] || fail "default krunner"
[ "$(cfgv kactivitymanagerd-pluginsrc/Plugin-org.kde.ActivityManager.Resources.Scoring/what-to-remember)" = 0 ] || fail "default history"

# 3. Auto theme: Plasma's switch on, no explicit scheme call, fixed-times Night Light.
newstate; preset 'theme=auto\n'; run --preset "$tmp/preset"
has 'kwriteconfig6 kdeglobals/KDE/AutomaticLookAndFeel=true'
hasnt 'plasma-apply-colorscheme ZeeOS'
sched_check
[ "$rc" = 0 ] && grep -q 'theme=auto' <<<"$out" || fail "auto: rc=$rc $out"
# Auto reads back with an accent only if the accent was applied: it is applied (default).
grep -q 'accent=#3d7ae0' <<<"$out" || fail "auto accent: $out"

# 3b. Readback checks the stores: a stored Source=Location schedule is caught for auto, and reported custom for privacy.
newstate; preset 'theme=auto\n'
run --preset "$tmp/preset"; expect_marker 'ZEEOS_FIRSTRUN_OK layout=hybrid theme=auto accent=#3d7ae0 privacy=default'
printf Location > "$CFG/knighttimerc/General/Source"
# Sourced from a file, not <(...): bash 3.2 cannot source a process substitution.
sed -n '/^rcfg()/p;/^SCHED_/p;/^schedule_ok()/,/^}/p;/^privacy_read()/,/^}/p;/^SCORING=/p' $drv > "$tmp/fns.sh"
out=$(PATH=$bin:$PATH HOME=$tmp/home bash -c ". \"$tmp/fns.sh\"; privacy_read")
[ "$out" = custom ] || fail "Source=Location must read back custom, got '$out'"
# A kwin Mode=Times (invalid in 6.8.4) is not accepted either.
printf Times > "$CFG/knighttimerc/General/Source"; printf Times > "$CFG/kwinrc/NightColor/Mode"
out=$(PATH=$bin:$PATH HOME=$tmp/home bash -c ". \"$tmp/fns.sh\"; privacy_read")
[ "$out" = custom ] || fail "kwin Mode=Times must read back custom, got '$out'"

# 4. Skip applies nothing but sets the done flag.
newstate; preset 'skip=true\n'; run --preset "$tmp/preset"
expect_marker 'ZEEOS_FIRSTRUN_OK skipped=true'
hasnt 'zee-layout'; hasnt plasma-apply
[ "$(cfgv zeeosrc/FirstRun/Done)" = true ] || fail "skip: no done flag"

# 5. Bad presets: FAIL marker, nothing applied, no done flag. Never sourced: a command in the file doesn't run.
for bad in 'layout=tiling\n' 'theme=sepia\n' 'accent=red\n' 'accent=#12345\n' 'privacy=paranoid\n' 'colour=blue\n' 'nonsense\n' 'skip=maybe\n' '$(touch '"$tmp"'/pwned)\n'; do
    newstate; preset "$bad"; run --preset "$tmp/preset"
    expect_fail preset
    [ ! -s "$CFG/calls" ] || fail "bad preset '$bad' applied something: $(calls)"
    [ ! -e "$CFG/zeeosrc/FirstRun/Done" ] || fail "bad preset set the done flag"
done
[ ! -e "$tmp/pwned" ] || fail "preset was sourced"
newstate; run --preset "$tmp/missing"; expect_fail preset

# 6. Tool failures become markers for the failing step.
newstate; preset 'layout=mac\n'; FAKE_FAIL_LAYOUT=1 run --preset "$tmp/preset"; expect_fail layout
[ ! -e "$CFG/zeeosrc/FirstRun/Done" ] || fail "failed apply set the done flag"
newstate; preset 'privacy=strict\n'; FAKE_FAIL_WRITE=historyBehavior run --preset "$tmp/preset"; expect_fail privacy
newstate; preset 'layout=mac\n'; FAKE_FAIL_WRITE=Version run --preset "$tmp/preset"; expect_fail done-flag

# 7. Readback is real: a tool that silently doesn't apply the layout is caught.
newstate; preset 'layout=mac\n'
printf '#!/bin/bash\ncase $1 in get) echo hybrid;; esac\n' > "$bin/zee-layout"
run --preset "$tmp/preset"; expect_fail layout
# Restore the real fake for the rest.
cat > "$bin/zee-layout" <<'EOF'
#!/bin/bash
echo "zee-layout $*" >> "$CFG/calls"
case $1 in
    set) mkdir -p "$CFG/zeeosrc/Layout"; printf '%s' "$2" > "$CFG/zeeosrc/Layout/Mode";;
    get) if [ -f "$CFG/zeeosrc/Layout/Mode" ]; then cat "$CFG/zeeosrc/Layout/Mode"; echo; else echo hybrid; fi;;
esac
EOF

# 8. Autostart gating: runs the UI only without the done flag, outside a live session, on Wayland.
live=$tmp/cmdline-live; echo 'BOOT_IMAGE=/vmlinuz quiet rd.live.image root=live:CDLABEL=ZEEOS' > "$live"
inst=$tmp/cmdline-inst; echo 'BOOT_IMAGE=/vmlinuz root=UUID=1 ro quiet' > "$inst"
export FAKE_QML_PRESET='layout=windows\ntheme=light\naccent=#2fa36b\nprivacy=default\n'
newstate; WAYLAND_DISPLAY=wayland-0 ZEEOS_FIRSTRUN_CMDLINE=$inst run --autostart
[ "$rc" = 0 ] || fail "autostart: $rc $out"
has 'qml /q/Main.qml QML_XHR_ALLOW_FILE_WRITE=1'; has 'zee-layout set windows'
[ "$(cfgv zeeosrc/FirstRun/Done)" = true ] || fail "autostart: no done flag"
# Second login: the flag is set, nothing runs.
: > "$CFG/calls"; WAYLAND_DISPLAY=wayland-0 ZEEOS_FIRSTRUN_CMDLINE=$inst run --autostart
[ "$rc" = 0 ] && [ ! -s "$CFG/calls" ] || fail "autostart ran with the done flag: $(calls)"
# Live session, and no Wayland: nothing runs.
newstate; WAYLAND_DISPLAY=wayland-0 ZEEOS_FIRSTRUN_CMDLINE=$live run --autostart
[ "$rc" = 0 ] && ! grep -q '^qml' "$CFG/calls" || fail "autostart ran in the live session"
newstate; env -u WAYLAND_DISPLAY ZEEOS_FIRSTRUN_CMDLINE=$inst PATH=$bin:$PATH HOME=$tmp/home ZEEOS_FIRSTRUN_QML_DIR=/q bash "$drv" --autostart
! grep -q '^qml' "$CFG/calls" || fail "autostart ran without Wayland"
# A closed window (UI wrote nothing): no apply and no done flag, so it returns next login.
newstate; FAKE_QML_PRESET='' ZEEOS_FIRSTRUN_CMDLINE=$inst WAYLAND_DISPLAY=wayland-0 run --autostart
[ "$rc" = 0 ] && has 'qml /q/Main.qml QML_XHR_ALLOW_FILE_WRITE=1' && hasnt 'zee-layout' || fail "closed window: $rc $(calls)"
[ ! -e "$CFG/zeeosrc/FirstRun/Done" ] || fail "closed window set the done flag"
# UI Skip: applies nothing, sets the flag.
newstate; FAKE_QML_PRESET='skip=true\n' ZEEOS_FIRSTRUN_CMDLINE=$inst WAYLAND_DISPLAY=wayland-0 run --autostart
hasnt 'zee-layout'; [ "$(cfgv zeeosrc/FirstRun/Done)" = true ] || fail "UI skip: no done flag"

# 9. Re-run (no flag) ignores the done flag and the live check; --preset ignores the live check.
newstate; mkdir -p "$CFG/zeeosrc/FirstRun"; printf true > "$CFG/zeeosrc/FirstRun/Done"
ZEEOS_FIRSTRUN_CMDLINE=$live run
[ "$rc" = 0 ] && has 'zee-layout set windows' || fail "re-run: $rc $(calls)"
newstate; preset 'layout=hybrid\n'; ZEEOS_FIRSTRUN_CMDLINE=$live run --preset "$tmp/preset"
expect_marker 'ZEEOS_FIRSTRUN_OK layout=hybrid theme=light accent=#3d7ae0 privacy=default'

# 10. Usage errors.
run --bogus; [ "$rc" = 2 ] || fail "usage rc $rc"
run --preset; [ "$rc" = 2 ] || fail "preset without file rc $rc"

# 11. Packaging sanity: autostart and launcher entries.
a=desktop/firstrun/etc/xdg/autostart/zeeos-firstrun.desktop
grep -qx 'Exec=zee-firstrun --autostart' "$a" || fail "autostart Exec"
grep -qx 'Exec=zee-firstrun' desktop/firstrun/usr/share/applications/zeeos-firstrun.desktop || fail "launcher Exec"
grep -q '^Categories=.*Settings' desktop/firstrun/usr/share/applications/zeeos-firstrun.desktop || fail "launcher category"
[ -f desktop/firstrun/usr/share/zeeos/firstrun/Main.qml ] || fail "Main.qml missing"
echo "firstrun-selftest: OK"
