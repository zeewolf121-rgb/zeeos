#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Fixture tests for the ZeeOS-rebuild half of the closure (ADR-0011): the sha256 fail-closed check that
# runs before kiwi, the lock's origin column, the repo block, and the spec delta. Needs no network,
# containers or rpm tools; it does NOT build any RPM (that needs the tools image, see build/README.md).
# Usage: build/tests/zeeos-closure-test.sh
# shellcheck disable=SC2015  # "A && ok || bad": ok and bad always succeed
set -uo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# shellcheck source=build/pin/lib.sh
source "$root/build/pin/lib.sh"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
pass=0; fail=0
ok()  { pass=$((pass + 1)); echo "ok   $1"; }
bad() { fail=$((fail + 1)); echo "FAIL $1"; }
# expect <pass|fail> <name> <command...>
expect() {
  local want="$1" name="$2"; shift 2
  if "$@" >"$tmp/out" 2>&1; then got=pass; else got=fail; fi
  if [[ "$got" == "$want" ]]; then ok "$name"; else bad "$name (wanted $want)"; sed 's/^/     /' "$tmp/out"; fi
}
has_msg() { grep -q "$1" "$tmp/out"; }

# --- fixture: a closure dir with two ZeeOS binaries and their SRPM -----------------------------
mkfix() {   # mkfix <dir>: writes <dir>/zeeos/*.rpm and <dir>/packages.lock
  local d="$1"
  rm -rf "$d"; mkdir -p "$d/zeeos"
  printf 'calamares-bytes' >"$d/zeeos/calamares-3.3.14-5.zeeos1.fc44.x86_64.rpm"
  printf 'libs-bytes' >"$d/zeeos/calamares-libs-3.3.14-5.zeeos1.fc44.x86_64.rpm"
  printf 'srpm-bytes' >"$d/zeeos/calamares-3.3.14-5.zeeos1.fc44.src.rpm"
  {
    echo "# zeeos packages.lock v1 fixture"
    echo "bash 0:5.3-1.fc44.x86_64 $(printf 'x%.0s' {1..64}) bash"
    echo "calamares 0:3.3.14-5.zeeos1.fc44.x86_64 $(sha256sum "$d/zeeos/calamares-3.3.14-5.zeeos1.fc44.x86_64.rpm" | cut -d' ' -f1) calamares zeeos-rebuild"
    echo "calamares-libs 0:3.3.14-5.zeeos1.fc44.x86_64 $(sha256sum "$d/zeeos/calamares-libs-3.3.14-5.zeeos1.fc44.x86_64.rpm" | cut -d' ' -f1) calamares zeeos-rebuild"
    echo "calamares 0:3.3.14-5.zeeos1.fc44.src $(sha256sum "$d/zeeos/calamares-3.3.14-5.zeeos1.fc44.src.rpm" | cut -d' ' -f1) calamares zeeos-rebuild-src"
  } >"$d/packages.lock"
}
fx="$tmp/fx"
verify() { pin_verify_zeeos "$fx/packages.lock" "$fx/zeeos" "$@"; }

mkfix "$fx"
expect pass "intact zeeos/ matches the lock" verify
expect pass "lock helpers: 3 zeeos lines, 1 Fedora line" bash -c "
  source '$root/build/pin/lib.sh'
  [[ \$(pin_lock_lines '$fx/packages.lock' zeeos-rebuild | wc -l) == 2 && \$(pin_lock_lines '$fx/packages.lock' zeeos-rebuild-src | wc -l) == 1 &&
     \$(pin_lock_lines '$fx/packages.lock' fedora | wc -l) == 1 ]]"
expect pass "SRPM line is not an installable identity" bash -c "
  source '$root/build/pin/lib.sh'
  [[ \$(pin_lock_identities '$fx/packages.lock' | wc -l) == 3 ]] && ! pin_lock_identities '$fx/packages.lock' | grep -q '\.src'"
expect pass "pin_lock_has_zeeos: true for the fixture" pin_lock_has_zeeos "$fx/packages.lock"

mkfix "$fx"; printf 'tampered' >"$fx/zeeos/calamares-3.3.14-5.zeeos1.fc44.x86_64.rpm"
expect fail "tampered RPM is rejected" verify
has_msg "does not match the lock" && ok "  ... and says why" || bad "  ... message"
expect pass "tampered RPM passes identity-only (explicit rebuild mode)" verify identity-only

mkfix "$fx"; rm "$fx/zeeos/calamares-libs-3.3.14-5.zeeos1.fc44.x86_64.rpm"
expect fail "missing locked RPM is rejected" verify
has_msg "missing calamares-libs" && ok "  ... and names it" || bad "  ... message"
expect fail "missing locked RPM is rejected even in identity-only mode" verify identity-only

mkfix "$fx"; printf 'extra' >"$fx/zeeos/sddm-0.21.0-13.zeeos1.fc44.x86_64.rpm"
expect fail "unlocked RPM in zeeos/ is rejected" verify
has_msg "sddm-0.21.0-13.zeeos1.fc44.x86_64.rpm is not in the lock" && ok "  ... and names it" || bad "  ... message"

mkfix "$fx"; rm "$fx/zeeos/calamares-3.3.14-5.zeeos1.fc44.src.rpm"
expect fail "missing SRPM is rejected (sources ship with the binaries)" verify

# Mixed Fedora/ZeeOS closures.
mkfix "$fx"; echo "calamares 0:3.3.14-5.fc44.x86_64 $(printf 'a%.0s' {1..64}) calamares" >>"$fx/packages.lock"
expect fail "same package locked as both Fedora and zeeos-rebuild is rejected" verify
has_msg "both as a Fedora" && ok "  ... and says why" || bad "  ... message"

mkfix "$fx"
sed -i 's/^calamares-libs 0:3.3.14-5.zeeos1.fc44.x86_64/calamares-libs 0:3.3.14-5.fc44.x86_64/' "$fx/packages.lock"
expect fail "zeeos-rebuild line without the .zeeos release marker is rejected" verify
has_msg "no .zeeos release marker" && ok "  ... and says why" || bad "  ... message"

mkfix "$fx"
expect pass "a Fedora-only closure with no zeeos/ dir has no zeeos lines" bash -c "
  source '$root/build/pin/lib.sh'
  grep -v zeeos '$fx/packages.lock' >'$tmp/fed.lock'
  ! pin_lock_has_zeeos '$tmp/fed.lock'"
expect pass "Fedora lines (no origin column) stay Fedora" bash -c "
  source '$root/build/pin/lib.sh'
  grep -v zeeos '$fx/packages.lock' >'$tmp/fed.lock'
  [[ \$(pin_lock_lines '$tmp/fed.lock' fedora | wc -l) == 1 ]]"
# An empty zeeos/ dir against a lock that names ZeeOS RPMs must fail, not pass vacuously.
mkdir -p "$tmp/empty"
expect fail "empty zeeos/ dir against a zeeos lock fails" pin_verify_zeeos "$fx/packages.lock" "$tmp/empty"
# ... and unlocked RPMs against a Fedora-only lock too.
grep -v zeeos "$fx/packages.lock" >"$tmp/fed.lock"
expect fail "zeeos RPMs present but the lock names none is rejected" pin_verify_zeeos "$tmp/fed.lock" "$fx/zeeos"

# --- kiwi repo block: second repo unsigned, Fedora repo keeps gpgcheck ---------------------------
cp "$root/build/arch/x86_64/repos-pinned.xml" "$tmp/repos.xml"
sed -i 's|@CLOSURE_DIR@|/c|' "$tmp/repos.xml"
pin_inject_zeeos_repo "$tmp/repos.xml" /c/zeeos
expect pass "repos.xml: closure repo keeps package_gpgcheck=true" grep -q 'alias="zeeos-closure" package_gpgcheck="true"' "$tmp/repos.xml"
expect pass "repos.xml: zeeos-rebuild repo is unsigned and points at zeeos/" bash -c "
  grep -q 'alias=\"zeeos-rebuild\".*package_gpgcheck=\"false\"' '$tmp/repos.xml' && grep -q 'dir:///c/zeeos' '$tmp/repos.xml'"
expect pass "repos.xml: still well-formed XML with two repositories" bash -c "
  python3 -I -c 'import sys,xml.dom.minidom as m; d=m.parse(sys.argv[1]); sys.exit(0 if len(d.getElementsByTagName(\"repository\"))==2 else 1)' '$tmp/repos.xml'"
cp "$root/build/arch/aarch64/repos-pinned.xml" "$tmp/repos2.xml"
pin_inject_zeeos_repo "$tmp/repos2.xml" ""
expect pass "repos.xml without ZeeOS RPMs: no zeeos-rebuild repo, no leftover placeholder" bash -c "
  ! grep -q 'zeeos-rebuild\|@ZEEOS_REPO@' '$tmp/repos2.xml'"
expect pass "installed-system rule: no repo shipped in overlays uses package_gpgcheck=false" bash -c "
  ! grep -rIl 'package_gpgcheck=.false' '$root/desktop' '$root/build/common' '$root/build/arch/x86_64/root' '$root/build/arch/aarch64/root' 2>/dev/null | grep -q ."

# --- source.lock gate: never builds on a guessed or missing hash ---------------------------------
arch="$(uname -m)"
# A copy of build/rpms and build/pin with the hash blanked: build.sh resolves paths from its own location.
mkdir -p "$tmp/tree/build"; cp -R "$root/build/rpms" "$root/build/pin" "$tmp/tree/build/"
sed -i.bak 's/^SRPM_SHA256=.*/SRPM_SHA256=/' "$tmp/tree/build/rpms/calamares/source.lock"
expect fail "build.sh refuses an empty SRPM_SHA256" bash "$tmp/tree/build/rpms/build.sh" "$arch" "$tmp/o"
has_msg "BLOCKED" && ok "  ... reports it as blocked" || bad "  ... message"
expect pass "calamares source.lock names a real NEVRA and a sha256, shared by both arches" bash -c "
  grep -q '^SRPM=calamares-3.3.14-5.fc44.src.rpm\$' '$root/build/rpms/calamares/source.lock' &&
  grep -qE '^SRPM_SHA256=[0-9a-f]{64}\$' '$root/build/rpms/calamares/source.lock' && [[ ! -e '$root/build/arch/x86_64/rpms' ]]"

# --- resolve guard: a ZeeOS rebuild is never pinned as Fedora's stock build -----------------------
printf 'bash 0:5.3-1.fc44.x86_64\ncalamares 0:3.3.14-5.fc44.x86_64\n' >"$tmp/with-calamares.ids"
printf 'bash 0:5.3-1.fc44.x86_64\ncalamares-libs-extra 0:1-1.fc44.x86_64\n' >"$tmp/without-calamares.ids"
expect fail "stock calamares resolved without zeeos.lock fails" pin_check_no_stock_rebuilds "$tmp/with-calamares.ids" "$root/build/rpms"
has_msg "calamares is a ZeeOS rebuild" && ok "  ... names the package" || bad "  ... message"
expect pass "a closure without calamares passes (prefix names don't match)" pin_check_no_stock_rebuilds "$tmp/without-calamares.ids" "$root/build/rpms"
expect pass "an unlocked source.lock (empty hash) doesn't trigger the guard" pin_check_no_stock_rebuilds "$tmp/with-calamares.ids" "$tmp/tree/build/rpms"

# --- spec delta ---------------------------------------------------------------------------------
cat >"$tmp/calamares.spec" <<'EOF'
Name:           calamares
Release:        5%{?dist}
Requires:       grub2
Requires:       setxkbmap
%ifarch x86_64
Requires:       grub2-efi-x64
%endif
EOF
expect pass "spec delta applies to a calamares-shaped spec" bash "$root/build/rpms/spec-delta.sh" calamares "$tmp/calamares.spec"
expect pass "  ... setxkbmap gone, release marked, other Requires kept" bash -c "
  ! grep -q setxkbmap '$tmp/calamares.spec' && grep -q '^Release:        5.zeeos1%{?dist}\$' '$tmp/calamares.spec' &&
  grep -q 'Requires:       grub2\$' '$tmp/calamares.spec' && grep -q 'grub2-efi-x64' '$tmp/calamares.spec'"
expect fail "spec delta fails when Fedora already dropped the Requires (delta no longer applies)" bash "$root/build/rpms/spec-delta.sh" calamares "$tmp/calamares.spec"
printf 'Release: 5%%{?dist}\nRequires: setxkbmap\nRequires: setxkbmap\n' >"$tmp/dup.spec"
expect fail "spec delta fails on an ambiguous spec" bash "$root/build/rpms/spec-delta.sh" calamares "$tmp/dup.spec"
expect fail "spec delta rejects an unknown package" bash "$root/build/rpms/spec-delta.sh" nosuch "$tmp/calamares.spec"
# sddm (F3): X11 goes via rpmbuild --without x11, so the spec must keep xinit behind that bcond.
cat >"$tmp/sddm.spec" <<'EOF'
%bcond x11 %[%{undefined rhel} || 0%{?rhel} < 10]
Name:           sddm
Release:        13%{?dist}
%if %{with x11}
Requires: xorg-x11-xinit
%endif
EOF
cp "$tmp/sddm.spec" "$tmp/sddm-orig.spec"
expect pass "sddm spec delta applies to an sddm-shaped spec" bash "$root/build/rpms/spec-delta.sh" sddm "$tmp/sddm.spec"
expect pass "  ... release marked, xinit still gated on the x11 bcond" bash -c "
  grep -q '^Release:        13.zeeos1%{?dist}\$' '$tmp/sddm.spec' && grep -q '^%if %{with x11}\$' '$tmp/sddm.spec'"
sed '/^%if %{with x11}$/d; /^%endif$/d' "$tmp/sddm-orig.spec" >"$tmp/sddm-ungated.spec"
expect fail "sddm spec delta fails when xinit is no longer behind the x11 bcond" bash "$root/build/rpms/spec-delta.sh" sddm "$tmp/sddm-ungated.spec"
expect pass "sddm source.lock builds --without x11 and names a real NEVRA" bash -c "
  grep -q '^SRPM=sddm-0.21.0-13.fc44.src.rpm\$' '$root/build/rpms/sddm/source.lock' &&
  grep -q '^RPMBUILD_OPTS=--without x11\$' '$root/build/rpms/sddm/source.lock'"

# --- oem-only identities in the lock (#277): the live ISO check tolerates exactly those -------------
printf '# oem-only=plasma-setup 0:6.6.4-1.fc44.aarch64\n# oem-only=dracut-kiwi-oem-repart 0:11.1.1-2.fc44.noarch\nfoo 0:1-1.fc44.aarch64 aa foo\n' >"$tmp/oem.lock"
printf -- '-dracut-kiwi-oem-repart 0:11.1.1-2.fc44.noarch\n-plasma-setup 0:6.6.4-1.fc44.aarch64\n' >"$tmp/d-ok"
printf -- '-plasma-setup 0:6.6.4-1.fc44.aarch64\n' >"$tmp/d-missing-oem"
printf -- '-dracut-kiwi-oem-repart 0:11.1.1-2.fc44.noarch\n-plasma-setup 0:6.6.4-1.fc44.aarch64\n-foo 0:1-1.fc44.aarch64\n' >"$tmp/d-extra-lock"
printf -- '-dracut-kiwi-oem-repart 0:11.1.1-2.fc44.noarch\n-plasma-setup 0:6.6.4-1.fc44.aarch64\n+bar 0:1-1.fc44.aarch64\n' >"$tmp/d-unlocked"
: >"$tmp/d-empty"
expect pass "live check: only the locked oem-only packages absent" pin_live_diff_ok "$tmp/oem.lock" "$tmp/d-ok"
expect fail "live check: an oem-only package present on the ISO is drift" pin_live_diff_ok "$tmp/oem.lock" "$tmp/d-missing-oem"
expect fail "live check: another locked package missing from the ISO fails" pin_live_diff_ok "$tmp/oem.lock" "$tmp/d-extra-lock"
expect fail "live check: a package on the ISO that is not locked fails" pin_live_diff_ok "$tmp/oem.lock" "$tmp/d-unlocked"
expect fail "live check: a lock with oem-only entries but an exact match fails" pin_live_diff_ok "$tmp/oem.lock" "$tmp/d-empty"
printf 'foo 0:1-1.fc44.x86_64 aa foo\n' >"$tmp/plain.lock"
expect pass "live check: a lock without oem-only entries needs an exact match (x86_64)" pin_live_diff_ok "$tmp/plain.lock" "$tmp/d-empty"
expect fail "live check: ... and any drift fails" pin_live_diff_ok "$tmp/plain.lock" "$tmp/d-unlocked"

# --- per-combination "# only=" lines (ADR-0017): each image is checked against exactly its own set ---
# nmap: security images only. plasma-setup: the two oem disks. calamares: the two live ISOs.
printf '%s\n' '# only=security-live,security-oem nmap 0:7.95-1.fc44.aarch64' \
  '# only=oem,security-oem plasma-setup 0:6.6.4-1.fc44.aarch64' \
  '# only=live,security-live calamares 0:3.3.14-1.zeeos1.fc44.aarch64' \
  'foo 0:1-1.fc44.aarch64 aa foo' >"$tmp/ed.lock"
printf -- '-calamares 0:3.3.14-1.zeeos1.fc44.aarch64\n-nmap 0:7.95-1.fc44.aarch64\n' >"$tmp/d-oem"
printf -- '-nmap 0:7.95-1.fc44.aarch64\n-plasma-setup 0:6.6.4-1.fc44.aarch64\n' >"$tmp/d-live"
printf -- '-plasma-setup 0:6.6.4-1.fc44.aarch64\n' >"$tmp/d-sec-live"
printf -- '-calamares 0:3.3.14-1.zeeos1.fc44.aarch64\n' >"$tmp/d-sec-oem"
expect pass "only=: main live ISO lacks exactly the security and oem packages" pin_combo_diff_ok "$tmp/ed.lock" "$tmp/d-live" live
expect pass "only=: main oem disk lacks exactly the security and live packages" pin_combo_diff_ok "$tmp/ed.lock" "$tmp/d-oem" oem
expect pass "only=: security live ISO lacks exactly the oem packages" pin_combo_diff_ok "$tmp/ed.lock" "$tmp/d-sec-live" security-live
expect pass "only=: security oem disk lacks exactly the live packages" pin_combo_diff_ok "$tmp/ed.lock" "$tmp/d-sec-oem" security-oem
expect pass "only=: pin_live_diff_ok is the main live check" pin_live_diff_ok "$tmp/ed.lock" "$tmp/d-live"
expect fail "only=: a security package on the main ISO is drift" pin_combo_diff_ok "$tmp/ed.lock" "$tmp/d-sec-live" live
expect fail "only=: a security package missing from the security ISO is drift" pin_combo_diff_ok "$tmp/ed.lock" "$tmp/d-live" security-live
expect fail "only=: an unlocked package on the security ISO fails" bash -c "
  source '$root/build/pin/lib.sh'; cp '$tmp/d-sec-live' '$tmp/d-sec-plus'; echo '+bar 0:1-1.fc44.aarch64' >>'$tmp/d-sec-plus'
  pin_combo_diff_ok '$tmp/ed.lock' '$tmp/d-sec-plus' security-live"
expect pass "only=: a legacy oem-only lock means oem and security-oem" bash -c "
  source '$root/build/pin/lib.sh'
  [[ \"\$(pin_lock_not_in '$tmp/oem.lock' security-live)\" == \"\$(pin_lock_not_in '$tmp/oem.lock' live)\" ]] &&
  [[ -z \"\$(pin_lock_not_in '$tmp/oem.lock' security-oem)\" ]]"

echo "$pass passed, $fail failed"
[[ "$fail" == 0 ]]
