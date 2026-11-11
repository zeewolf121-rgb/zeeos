#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Offline checks of the ZEEOS_MEM / ZEEOS_MEM_TOP output of desktop/live/overlay/usr/libexec/zeeos-theme-check (#344):
# fixture /proc/meminfo, stub ps/getent/runuser, DRY_RUN=1. The script fails right after the memory lines (no
# Plasma session here), which also shows the theme pass/fail path still fails closed. Also parses with the
# harness's greps.
set -euo pipefail
cd "$(dirname "$0")/.."
chk=$PWD/desktop/live/overlay/usr/libexec/zeeos-theme-check
unit=desktop/live/overlay/usr/lib/systemd/system/zeeos-theme-check.service
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
fail() { echo "FAIL: $*" >&2; exit 1; }
mkdir "$tmp/bin"
cat >"$tmp/meminfo" <<'EOM'
MemTotal:        3952712 kB
MemFree:         1000000 kB
MemAvailable:    2795100 kB
Cached:           900000 kB
SwapCached:           77 kB
AnonPages:        700000 kB
Shmem:            250000 kB
Slab:             123456 kB
EOM
cat >"$tmp/bin/ps" <<'EOM'
#!/bin/bash
printf '%s\n' '500000 plasmashell' '300000 kwin_wayland' '200000 Isolated Web Co' '1000 a' '900 b' '800 c' \
    '700 d' '600 e' '500 f' '400 g' '300 h' '200 i'
EOM
printf '#!/bin/bash\necho "u:x:1:1::%s/home:/bin/sh"\n' "$tmp" >"$tmp/bin/getent"
printf '#!/bin/bash\nexit 1\n' >"$tmp/bin/runuser"
chmod +x "$tmp/bin/"*

run() {
  PATH="$tmp/bin:$PATH" DRY_RUN=1 MEM_SETTLE=0 LIVE_USER="$(id -un)" MEMINFO="$tmp/meminfo" \
    CMDLINE=/dev/null bash "$chk" 2>&1 || true
}
out=$(run)

[ "$(grep -ac '^ZEEOS_MEM ' <<<"$out")" = 1 ] || fail "want exactly one ZEEOS_MEM line: $out"
mem=$(grep -a '^ZEEOS_MEM ' <<<"$out")
# Existing fields, exact prefix and order (what vm/boot-test.sh and the phase-2 protocol rely on).
case $mem in
  "ZEEOS_MEM total_kb=3952712 available_kb=2795100 used_kb=1157612 "*) ;;
  *) fail "prefix changed: $mem" ;;
esac
# New fields, appended after used_kb.
case $mem in
  *" used_kb=1157612 shmem_kb=250000 cached_kb=900000 slab_kb=123456 anon_kb=700000"*) ;;
  *) fail "breakdown fields wrong: $mem" ;;
esac
# Harness-style parsing (vm/boot-test.sh memkv): by name, so appended fields cannot disturb it.
kv() { echo "$mem" | grep -o "$1=[0-9]*" | cut -d= -f2; }
[ "$(kv used_kb)" = 1157612 ] || fail "memkv used_kb"
[ "$(kv total_kb)" = 3952712 ] || fail "memkv total_kb"
[ "$(kv cached_kb)" = 900000 ] || fail "memkv cached_kb is not SwapCached"

# ZEEOS_MEM_TOP: ten lines, ranked, spaces replaced, never matched by '^ZEEOS_MEM '.
n=$(grep -ac '^ZEEOS_MEM_TOP ' <<<"$out" || true)
[ "$n" = 10 ] || fail "want 10 ZEEOS_MEM_TOP lines, got $n"
grep -aq '^ZEEOS_MEM_TOP rank=1 rss_kb=500000 name=plasmashell' <<<"$out" || fail "rank 1"
grep -aq '^ZEEOS_MEM_TOP rank=3 rss_kb=200000 name=Isolated_Web_Co' <<<"$out" || fail "space in comm"
if grep -aq 'rank=11' <<<"$out"; then fail "more than 10 lines"; fi
if grep -a '^ZEEOS_MEM ' <<<"$out" | grep -aq ZEEOS_MEM_TOP; then fail "summary matched a TOP line"; fi

# Pass/fail logic unchanged: no Plasma session here, so the light check must still fail.
grep -aq '^ZEEOS_THEME_FAIL light: plasma scheme' <<<"$out" || fail "light check no longer fails closed: $out"
# The sample comes before the light check.
m=$(grep -an '^ZEEOS_MEM ' <<<"$out" | cut -d: -f1)
f=$(grep -an '^ZEEOS_THEME_FAIL' <<<"$out" | cut -d: -f1)
[ "$m" -lt "$f" ] || fail "ZEEOS_MEM must precede the checks"

# Settle delay: default 60, env-overridable, and the unit timeout covers it.
# shellcheck disable=SC2016  # literal text of the script
grep -Fq 'MEM_SETTLE=${MEM_SETTLE:-60}' "$chk" || fail "default settle is not 60"
t=$(sed -n 's/^TimeoutStartSec=//p' "$unit")
[ "$t" -ge 900 ] || fail "unit timeout $t too low for settle + two 150 s holds"

echo "theme-check-selftest: OK"
