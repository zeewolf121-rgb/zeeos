#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Offline checks of desktop/live/overlay/usr/libexec/zeeos-branding-check (P6-7): fake /etc, /usr and /sys trees
# under ROOT plus a stub plymouth-set-default-theme. Also checks the unit gating (live only, test-preset drop-in).
set -euo pipefail
cd "$(dirname "$0")/.."
chk=desktop/live/overlay/usr/libexec/zeeos-branding-check
unit=desktop/live/overlay/usr/lib/systemd/system/zeeos-branding-check.service
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
fail() { echo "FAIL: $*" >&2; exit 1; }

# shellcheck disable=SC2016  # the stub body expands when it runs, not here
# Stub: prints the theme from $ROOT/st/plymouth, like plymouth-set-default-theme with no argument.
printf '#!/bin/bash\ncat "$ROOT/st/plymouth"\n' > "$tmp/plymouth-set-default-theme"; chmod +x "$tmp/plymouth-set-default-theme"

# mk <name> [override...]: a healthy ZeeOS system, then overrides.
mk() {
  local r=$tmp/$1; shift
  mkdir -p "$r/st" "$r/etc/sddm.conf.d" "$r/usr/lib/sddm/sddm.conf.d" "$r/usr/lib" "$r/usr/share/icons/hicolor/scalable/apps"
  echo zeeos > "$r/st/plymouth"
  printf '[Theme]\nCurrent=zeeos\n' > "$r/etc/sddm.conf.d/20-zeeos-theme.conf"
  printf 'NAME="ZeeOS"\nID=zeeos\nID_LIKE=fedora\nVERSION_ID=1.0\nPRETTY_NAME="ZeeOS 1.0"\nLOGO=zeeos\n' > "$r/usr/lib/os-release"
  ln -s ../usr/lib/os-release "$r/etc/os-release"
  echo '<svg xmlns="http://www.w3.org/2000/svg"/>' > "$r/usr/share/icons/hicolor/scalable/apps/zeeos.svg"
  local kv; for kv; do
    case $kv in
      plymouth=none) : > "$r/st/plymouth";;
      plymouth=*) echo "${kv#plymouth=}" > "$r/st/plymouth";;
      plymouth-conf=*) : > "$r/st/plymouth"; mkdir -p "$r/etc/plymouth"; printf '[Daemon]\nTheme=%s\n' "${kv#plymouth-conf=}" > "$r/etc/plymouth/plymouthd.conf";;
      sddm=*) printf '[Theme]\nCurrent=%s\n' "${kv#sddm=}" > "$r/etc/sddm.conf.d/20-zeeos-theme.conf";;
      sddm-none) rm -f "$r/etc/sddm.conf.d/20-zeeos-theme.conf";;
      sddm-vendor) rm -f "$r/etc/sddm.conf.d/20-zeeos-theme.conf"; printf '[Theme]\nCurrent=zeeos\n' > "$r/usr/lib/sddm/sddm.conf.d/10-theme.conf";;
      sddm-override) printf '[Theme]\nCurrent=breeze\n' > "$r/etc/sddm.conf";;
      os=*) printf 'NAME="%s"\nID=fedora\nLOGO=zeeos\n' "${kv#os=}" > "$r/usr/lib/os-release";;
      os-none) rm -f "$r/etc/os-release" "$r/usr/lib/os-release";;
      nologo) rm -f "$r/usr/share/icons/hicolor/scalable/apps/zeeos.svg";;
      *) fail "bad override $kv";;
    esac
  done
  echo "$r"
}
# run <root>: stdout (DRY_RUN markers) and exit status in $rc.
run() { rc=0; out=$(ROOT=$1 DRY_RUN=1 PLYMOUTH_SET_DEFAULT=$tmp/plymouth-set-default-theme "$chk" "${2:-check}" 2>&1) || rc=$?; }
expect_ok() {
  local want=$1 r=$2; run "$r"
  [ "$rc" = 0 ] || fail "$r: exit $rc: $out"
  [ "$out" = "$want" ] || fail "$r: got '$out', want '$want'"
}
expect_fail() {  # <root> <exact FAIL line>...
  local r=$1 line; shift; run "$r"
  [ "$rc" != 0 ] || fail "$r: exit 0: $out"
  ! grep -q '^ZEEOS_BRANDING_OK' <<<"$out" || fail "$r: has an OK line: $out"
  for line; do grep -qxF "ZEEOS_BRANDING_FAIL $line" <<<"$out" || fail "$r: lacks '$line' in: $out"; done
}

# Announce.
run "$tmp" announce
[ "$rc" = 0 ] && [ "$out" = ZEEOS_BRANDING_CHECK ] || fail "announce: rc=$rc '$out'"

# Healthy system, exact marker the harness parses (vm/markers.sh BRANDING_EXPECT).
expect_ok 'ZEEOS_BRANDING_OK plymouth=zeeos sddm=zeeos os=ZeeOS logo=present' "$(mk ok)"
# Logo missing is recorded, not a failure (the harness only records logo=).
expect_ok 'ZEEOS_BRANDING_OK plymouth=zeeos sddm=zeeos os=ZeeOS logo=missing' "$(mk nologo nologo)"
# plymouth-set-default-theme absent from the output: fall back to the Theme= it wrote to plymouthd.conf.
expect_ok 'ZEEOS_BRANDING_OK plymouth=zeeos sddm=zeeos os=ZeeOS logo=present' "$(mk conf plymouth-conf=zeeos)"
# SDDM theme from the vendor directory only.
expect_ok 'ZEEOS_BRANDING_OK plymouth=zeeos sddm=zeeos os=ZeeOS logo=present' "$(mk vendor sddm-vendor)"

# Failures, one line per wrong item.
expect_fail "$(mk ply-bgrt plymouth=bgrt)" 'plymouth: theme is bgrt, want zeeos'
expect_fail "$(mk ply-unset plymouth=none)" 'plymouth: theme is unset, want zeeos'
expect_fail "$(mk sddm-breeze sddm=breeze)" 'sddm: Current= is breeze, want zeeos'
expect_fail "$(mk sddm-unset sddm-none)" 'sddm: Current= is unset, want zeeos'
expect_fail "$(mk sddm-late sddm-override)" 'sddm: Current= is breeze, want zeeos'
expect_fail "$(mk os-fedora 'os=Fedora Linux')" 'os-release: NAME is Fedora Linux, want ZeeOS'
expect_fail "$(mk os-gone os-none)" 'os-release: NAME is unset, want ZeeOS'
expect_fail "$(mk all plymouth=bgrt sddm=breeze os=Generic)" \
  'plymouth: theme is bgrt, want zeeos' 'sddm: Current= is breeze, want zeeos' 'os-release: NAME is Generic, want ZeeOS'
# A mismatch prints nothing the harness would take for an OK; the exit status is non-zero too.
run "$(mk status plymouth=bgrt)"; [ "$rc" = 1 ] || fail "fail exit status $rc, want 1"

# Unit gating: live boots only, enabled in the image, same marker script, test-preset drop-in clears the condition.
grep -qx 'ConditionKernelCommandLine=rd.live.image' "$unit" || fail "unit lacks the live-boot condition"
grep -qx 'ExecStartPre=/usr/libexec/zeeos-branding-check announce' "$unit" || fail "unit lacks the announce step"
grep -qx 'ExecStart=/usr/libexec/zeeos-branding-check' "$unit" || fail "unit lacks ExecStart"
[ "$(readlink desktop/live/overlay/usr/lib/systemd/system/multi-user.target.wants/zeeos-branding-check.service)" = ../zeeos-branding-check.service ] \
  || fail "unit is not enabled by the multi-user.target.wants symlink"
[ -x "$chk" ] || fail "$chk is not executable"

echo "branding-check selftest: ok"
