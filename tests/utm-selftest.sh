#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Offline checks of vm/utm/make-bundle.sh and vm/utm/utm-test.sh (#278): dry runs, a fixture bundle built from a stand-in
# disk, plist validation and serial-log replay through a fake QEMU. Nothing boots; the real run is the Mac cell.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
die() { echo "FAIL: $*" >&2; exit 1; }

# qemu-img shim: creates an empty file named by the last argument. fake QEMU as in selftest.sh.
# shellcheck disable=SC2016  # the $ expressions belong to the shim script
printf '#!/bin/sh\nfor a; do last=$a; done; printf x > "$last"\n' > "$tmp/qemu-img"
printf '#!/bin/sh\nexec python3 -I "%s" "$@"\n' "$PWD/tests/fake-qemu.py" > "$tmp/qemu"
chmod +x "$tmp/qemu-img" "$tmp/qemu"
fw=$tmp/fw; : > "$fw"

# make-bundle: dry run writes nothing and prints the pipeline.
out=$(DRY_RUN=1 VERSION=1.2.3 OUT="$tmp/dry" vm/utm/make-bundle.sh)
for pat in 'convert -c -f raw -O qcow2' 'utm-config.py render' 'utm-config.py zip' 'zeeos-1.2.3-aarch64.utm.zip'; do
  grep -q -- "$pat" <<<"$out" || die "dry run lacks '$pat'"
done
[ ! -e "$tmp/dry" ] || die "dry run wrote files"
if VERSION='a b' DRY_RUN=1 vm/utm/make-bundle.sh >/dev/null 2>&1; then die "bad VERSION accepted"; fi
if DISK="$tmp/nonexistent" OUT="$tmp/x" vm/utm/make-bundle.sh >/dev/null 2>&1; then die "missing disk accepted"; fi

# make-bundle: fixture build and layout.
disk=$tmp/oem.raw; printf 'raw' > "$disk"
VERSION=1.2.3 DISK=$disk OUT=$tmp/b QEMU_IMG=$tmp/qemu-img vm/utm/make-bundle.sh >/dev/null
b=$tmp/b/zeeos-1.2.3-aarch64.utm
[ -s "$b/config.plist" ] && [ -f "$b/Data/zeeos-1.2.3-aarch64.qcow2" ] && [ -f "$tmp/b/zeeos-1.2.3-aarch64.utm.zip" ] || die "bundle layout"
python3 -I - "$b/config.plist" "$tmp/b/zeeos-1.2.3-aarch64.utm.zip" <<'PY'
import plistlib, sys, zipfile
p = plistlib.load(open(sys.argv[1], "rb"))
assert p["System"]["MemorySize"] == 4096 and p["System"]["CPUCount"] == 4 and p["System"]["Target"] == "virt"
assert p["Backend"] == "QEMU" and p["QEMU"]["UEFIBoot"] is True
assert p["Network"][0]["MacAddress"].startswith("5A:") and len(p["Network"][0]["MacAddress"]) == 17
assert p["Serial"] == [] and p["Sound"] == [] and p["System"]["JITCacheSize"] == 0
assert p["Drive"][0]["ImageName"] == "zeeos-1.2.3-aarch64.qcow2"
assert p["Display"][0]["Hardware"] == "virtio-gpu-pci" and p["Network"][0]["Hardware"] == "virtio-net-pci"
assert p["Sharing"]["ClipboardSharing"] is True
names = zipfile.ZipFile(sys.argv[2]).namelist()
assert names == ["zeeos-1.2.3-aarch64.utm/Data/zeeos-1.2.3-aarch64.qcow2", "zeeos-1.2.3-aarch64.utm/config.plist"], names
PY
VERSION=1.2.3 DISK=$disk OUT=$tmp/b2 QEMU_IMG=$tmp/qemu-img vm/utm/make-bundle.sh >/dev/null
cmp "$tmp/b/zeeos-1.2.3-aarch64.utm.zip" "$tmp/b2/zeeos-1.2.3-aarch64.utm.zip" || die "zip is not reproducible"

# A zip with a path escape is refused.
python3 -I -c 'import sys, zipfile; zipfile.ZipFile(sys.argv[1], "w").writestr("../evil", "x")' "$tmp/evil.zip"
if python3 -I vm/utm/utm-config.py unzip "$tmp/evil.zip" "$tmp/evil-dest" 2>/dev/null; then die "unsafe zip accepted"; fi
mkdir -p "$tmp/evil-dest" && ! python3 -I vm/utm/utm-config.py unzip "$tmp/evil.zip" "$tmp/evil-dest" 2>/dev/null || die "unsafe zip accepted"

# utm-test dry run uses the plist's values.
out=$(DRY_RUN=1 BUNDLE=$tmp/b/zeeos-1.2.3-aarch64.utm.zip OUT=$tmp/dry-t FW_CODE=$fw FW_VARS=$fw vm/utm/utm-test.sh)
for pat in 'qemu-system-aarch64' '-m 4096' '-smp 4' '-machine virt' 'virtio-gpu-pci' 'virtio-net-pci' 'overlay.qcow2'; do
  grep -q -- "$pat" <<<"$out" || die "utm-test dry run lacks '$pat': $out"
done
if grep -q 'media=cdrom' <<<"$out"; then die "utm-test attached an ISO"; fi
if BUNDLE=$tmp/nonexistent vm/utm/utm-test.sh >/dev/null 2>&1; then die "missing bundle accepted"; fi

# utm_replay <fixture> <pass|fail> <env assignment or -> <junit pattern>...
utm_replay() {
  local fx=$1 want=$2 extra=$3 o rc=0; shift 3
  o=$tmp/t-${fx%.log}-${extra//[^a-z0-9]/}
  # FXDIR holds only the generated phase-6 logs; every other fixture still comes from tests/fixtures.
  local src=tests/fixtures/$fx; [ -z "${FXDIR:-}" ] || [ ! -e "$FXDIR/$fx" ] || src=$FXDIR/$fx
  env FAKE_SERIAL=$src QEMU_BIN=$tmp/qemu QEMU_IMG=$tmp/qemu-img FW_CODE=$fw FW_VARS=$fw \
    BUNDLE=$tmp/b/zeeos-1.2.3-aarch64.utm.zip OUT=$o SETTLE=0 TIMEOUT=6 HARDENING_TIMEOUT=3 ${extra/#-/X=} \
    vm/utm/utm-test.sh >"$o.log" 2>&1 || rc=$?
  if { [ "$want" = pass ] && [ "$rc" != 0 ]; } || { [ "$want" = fail ] && [ "$rc" = 0 ]; }; then
    cat "$o.log" >&2; die "$fx expected $want, exit $rc"
  fi
  for pat in "$@"; do grep -q -- "$pat" "$o/junit.xml" || { cat "$o/junit.xml" >&2; die "$fx: junit lacks '$pat'"; }; done
}
utm_replay serial-oem-ok.log pass - 'failures="0"' 'hardening" value="none"' 'plist_memory" value="4096"' 'plist_cpus" value="4"'
utm_replay serial-oem-sb-on.log pass - 'secureboot_kernel" value="enabled"'
utm_replay serial-oem-ok.log pass - 'secureboot_kernel" value="disabled"'
utm_replay serial-oem-hardening-ok.log pass - 'hardening" value="ok"'
utm_replay serial-oem-hardening-ok.log pass REQUIRE_HARDENING=1 'hardening" value="ok"'
utm_replay serial-oem-ok.log fail REQUIRE_HARDENING=1 'hardening-timeout'
utm_replay serial-oem-hardening-liveoff.log fail - 'autoupdate=on'
utm_replay serial-oem-hardening-fail.log fail - 'hardening-fail' 'firewall: inactive'
utm_replay serial-oem-hardening-missing.log fail - 'hardening-timeout'
utm_replay serial-oem-no-sddm.log fail - 'missing_markers" value="sddm"'
utm_replay serial-oem-failed.log fail - 'boot_failed'
utm_replay serial-oem-wizard-died.log fail - 'wizard_session_ended'

# Phase-6 markers (phase-6.md). The tails are appended to the real oem console log; SEED_USER=1 makes ZEEOS_DESKTOP_READY part
# of the pass marker and attaches the seed disk that creates the first user.
mkdir -p "$tmp/fx"
for t in ok branding-fail firstrun-missing ram-over no-announce; do
  cat tests/fixtures/serial-oem-ok.log "tests/fixtures/serial-utm-p6-$t.tail" > "$tmp/fx/serial-oem-p6-$t.log"
done
export FXDIR=$tmp/fx
utm_replay serial-oem-p6-ok.log pass SEED_USER=1 'failures="0"' 'branding" value="ok"' 'firstrun" value="ok"' \
  'idle_ram_mb" value="976"' 'seed_user" value="1"' 'branding_logo" value="present"'
sd=$tmp/t-serial-oem-p6-ok-1  # utm_replay names the directory after the lower-case/digit part of the env assignment
grep -q '^user=zee$' "$sd/seed.conf" && grep -q '^password=.' "$sd/seed.conf" \
  && grep -q '^firstrun_layout=hybrid$' "$sd/seed.conf" || die "seed disk preset lacks the first user"
[ -s "$sd/seed.img" ] || die "no seed disk"
# Without a seed, the same log passes on the OEM markers alone; the announced checks still count.
utm_replay serial-oem-p6-ok.log pass - 'failures="0"' 'seed_user" value="0"' 'branding" value="ok"'
# No ZEEOS_DESKTOP_READY with a seeded user: the pass marker is missing.
utm_replay serial-oem-ok.log fail SEED_USER=1 'timeout' 'seed_user" value="1"'
utm_replay serial-oem-p6-no-announce.log pass - 'failures="0"' 'branding" value="none"' 'firstrun" value="none"' 'idle_ram_mb" value="976"'
utm_replay serial-oem-p6-branding-fail.log fail SEED_USER=1 'branding-fail' 'theme is bgrt, want zeeos'
utm_replay serial-oem-p6-firstrun-missing.log fail SEED_USER=1 'firstrun-timeout' 'no ZEEOS_FIRSTRUN_OK'
utm_replay serial-oem-p6-ram-over.log fail - 'idle-ram-over' 'idle_ram_mb" value="1269"' 'limit 1200 MB'
utm_replay serial-oem-p6-ram-over.log pass MAX_IDLE_MB=1300 'failures="0"'
# The seed disk is only in the QEMU command with SEED_USER=1, and a dry run writes nothing.
out=$(DRY_RUN=1 SEED_USER=1 BUNDLE=$tmp/b/zeeos-1.2.3-aarch64.utm.zip OUT=$tmp/dry-seed FW_CODE=$fw FW_VARS=$fw vm/utm/utm-test.sh)
grep -q 'serial=ZEEOS-AUTOINSTALL' <<<"$out" || die "seed disk missing from the QEMU command"
[ ! -e "$tmp/dry-seed/seed.img" ] || die "dry run wrote the seed disk"
if grep -q 'ZEEOS-AUTOINSTALL' <<<"$(DRY_RUN=1 BUNDLE=$tmp/b/zeeos-1.2.3-aarch64.utm.zip OUT=$tmp/dry-noseed FW_CODE=$fw FW_VARS=$fw vm/utm/utm-test.sh)"; then
  die "seed disk attached without SEED_USER=1"; fi
unset FXDIR

# UTM refuses a config without a key it decodes unconditionally (Codex P1 on #313).
python3 -I - "$b/config.plist" "$tmp/broken.plist" <<'PY'
import plistlib, sys
p = plistlib.load(open(sys.argv[1], "rb")); del p["System"]["JITCacheSize"]; del p["Serial"]
plistlib.dump(p, open(sys.argv[2], "wb"))
PY
if err=$(python3 -I vm/utm/utm-config.py show "$tmp/broken.plist" 2>&1); then die "config without UTM keys accepted"; fi
grep -q 'System.JITCacheSize' <<<"$err" && grep -q 'Serial' <<<"$err" || die "missing keys not named: $err"

# A relative .utm directory: the overlay's backing file must be absolute (qemu-img resolves it against the overlay).
# shellcheck disable=SC2016  # the $ expressions belong to the shim script
printf '#!/bin/sh\necho "$@" >> "%s"\nfor a; do last=$a; done; printf x > "$last"\n' "$tmp/qimg.args" > "$tmp/qemu-img-log"
chmod +x "$tmp/qemu-img-log"
( cd "$tmp/b" && env FAKE_SERIAL="$OLDPWD/tests/fixtures/serial-oem-ok.log" QEMU_BIN=$tmp/qemu QEMU_IMG=$tmp/qemu-img-log \
    FW_CODE=$fw FW_VARS=$fw BUNDLE=zeeos-1.2.3-aarch64.utm OUT=$tmp/t-rel SETTLE=0 TIMEOUT=6 \
    "$OLDPWD/vm/utm/utm-test.sh" >"$tmp/t-rel.log" 2>&1 ) || { cat "$tmp/t-rel.log" >&2; die "relative bundle dir run failed"; }
grep -q -- "-b $tmp/b/zeeos-1.2.3-aarch64.utm/Data/" "$tmp/qimg.args" || die "backing file not absolute: $(cat "$tmp/qimg.args")"

# A hardening announcement and failure that arrive during SETTLE still fail the cell (Codex P2 on #313).
o=$tmp/t-late
( until grep -aq 'plasma-setup' "$o/serial.log" 2>/dev/null; do sleep 0.2; done; sleep 0.5
  printf 'ZEEOS_HARDENING_CHECK\nZEEOS_HARDENING_FAIL firewall: inactive\n' >> "$o/serial.log" ) &
rc=0; env FAKE_SERIAL=tests/fixtures/serial-oem-ok.log QEMU_BIN=$tmp/qemu QEMU_IMG=$tmp/qemu-img FW_CODE=$fw FW_VARS=$fw \
  BUNDLE=$tmp/b/zeeos-1.2.3-aarch64.utm.zip OUT=$o SETTLE=3 TIMEOUT=6 HARDENING_TIMEOUT=3 vm/utm/utm-test.sh >"$o.log" 2>&1 || rc=$?
wait
[ "$rc" != 0 ] && grep -q 'hardening-fail' "$o/junit.xml" || { cat "$o.log" "$o/junit.xml" >&2; die "late hardening failure ignored (exit $rc)"; }
# MIN_COLORS: the fake QEMU's screenshot is a flat image, so a gate above its colour count fails the cell.
utm_replay serial-oem-ok.log pass MIN_COLORS=1 'failures="0"'
utm_replay serial-oem-ok.log fail MIN_COLORS=100000 'screenshot-colors-'
echo "utm selftest ok"
