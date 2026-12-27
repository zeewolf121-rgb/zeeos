#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Build the ZeeOS live ISO with kiwi-ng. Needs root (loop devices); CI runs it on a full VM.
# Usage: build/build-iso.sh <arch> [out-dir]   (DRY_RUN=1 stages the description only)
# ZEEOS_PROFILE=oem builds the raw disk image for the UTM bundle (P5-5, `make utm-disk`) from the same
# description instead of the ISO: kiwi profile oem, default out dir out/<arch>-oem, no ISO checks.
# ZEEOS_EDITION=security builds the ZeeOS Security edition (ADR-0017): kiwi profile security on top of
# live or oem, default out dir out/<arch>-security[-oem], and a 1.9 GiB image size budget.
set -euo pipefail

arch="${1:?usage: build-iso.sh <arch> [out-dir]}"
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
profile="${ZEEOS_PROFILE:-live}"
edition="${ZEEOS_EDITION:-main}"
case "$edition" in
  main) esuf="" ;;
  security) esuf="-security" ;;
  *) echo "ZEEOS_EDITION must be main or security, not $edition" >&2; exit 2 ;;
esac
case "$profile" in
  live) out="${2:-$root/out/$arch$esuf}" ;;
  oem) out="${2:-$root/out/$arch$esuf-oem}" ;;
  *) echo "ZEEOS_PROFILE must be live or oem, not $profile" >&2; exit 2 ;;
esac
# The combination name used by the lock (build/pin/lib.sh): live, oem, security-live, security-oem.
if [[ "$edition" == main ]]; then combo="$profile"; else combo="$edition-$profile"; fi
# kiwi profiles for this image. The security edition adds its profile to live or oem.
kprof=(--profile "$profile")
if [[ "$edition" != main ]]; then kprof+=(--profile "$edition"); fi
src="$root/build/arch/$arch"
[[ -f "$src/config.xml" ]] || { echo "no image description for ARCH=$arch" >&2; exit 2; }

SOURCE_DATE_EPOCH="${SOURCE_DATE_EPOCH:-$(git -C "$root" log -1 --format=%ct)}"
export SOURCE_DATE_EPOCH
desc="$out/description"
rm -rf "$desc"
mkdir -p "$desc"
cp -a "$root/build/common/." "$desc/"
cp -a "$src/." "$desc/"
# Live desktop overlay (owned by desktop-shell): copied into the image root, never edited here.
mkdir -p "$desc/root"
cp -a "$root/desktop/live/overlay/." "$desc/root/"
# Hardening overlay (owned by security-hardener, ADR-0012): copied as-is, never edited here;
# skipped while absent (P5-2 adds it).
if [[ -d "$root/security/overlay" ]]; then cp -a "$root/security/overlay/." "$desc/root/"; fi
# Edition overlay (ADR-0017, owned by image-builder): only for that edition's images.
if [[ "$edition" != main ]]; then cp -a "$root/build/editions/$edition/root/." "$desc/root/"; fi
# ZeeOS wallpapers (owned by theme-designer): every Plasma wallpaper package in branding/wallpapers/
# (a directory with a metadata.json; src/ holds the generator and is not shipped).
mkdir -p "$desc/root/usr/share/wallpapers"
for pkg in "$root"/branding/wallpapers/*/metadata.json; do
  cp -a "$(dirname "$pkg")" "$desc/root/usr/share/wallpapers/"
done
# ZeeOS Aurorae window-decoration themes (owned by theme-designer): every theme directory in
# branding/aurorae/ (one with a metadata.json; src/ holds the generator and is not shipped).
mkdir -p "$desc/root/usr/share/aurorae/themes"
for theme in "$root"/branding/aurorae/*/metadata.json; do
  cp -a "$(dirname "$theme")" "$desc/root/usr/share/aurorae/themes/"
done
# Phase 6 branding (P6-4, asset paths fixed in docs/phases/phase-6.md). Each source is owned by another
# agent and skipped while absent (P6-2/P6-3/P6-5 add them); config.sh only activates what was copied.
# branding/logo/: zeeos-logo*.svg -> pixmaps, zeeos.svg -> the hicolor scalable apps icon (LOGO=zeeos).
if compgen -G "$root/branding/logo/zeeos*.svg" >/dev/null; then
  mkdir -p "$desc/root/usr/share/pixmaps" "$desc/root/usr/share/icons/hicolor/scalable/apps"
  for f in "$root"/branding/logo/zeeos-logo*.svg; do
    [[ ! -f "$f" ]] || cp -a "$f" "$desc/root/usr/share/pixmaps/"
  done
  if [[ -f "$root/branding/logo/zeeos.svg" ]]; then
    cp -a "$root/branding/logo/zeeos.svg" "$desc/root/usr/share/icons/hicolor/scalable/apps/zeeos.svg"
  fi
fi
# Plymouth and SDDM themes: the whole directory (REUSE .license files are not shipped).
for t in plymouth/zeeos:usr/share/plymouth/themes sddm/zeeos:usr/share/sddm/themes; do
  if [[ -d "$root/branding/${t%%:*}" ]]; then
    mkdir -p "$desc/root/${t##*:}"
    cp -a "$root/branding/${t%%:*}" "$desc/root/${t##*:}/"
    find "$desc/root/${t##*:}/zeeos" -name '*.license' -delete
  fi
done
# First-run wizard overlay (desktop-shell, P6-5): usr/ and etc/ trees; README and selftest are not shipped.
if [[ -d "$root/desktop/firstrun/usr" ]]; then
  cp -a "$root/desktop/firstrun/usr" "$root/desktop/firstrun/etc" "$desc/root/"
  chmod 0755 "$desc/root/usr/bin/zee-firstrun"
fi
# kinfocenter "About this System" (ADR-0014 Decision 5): matches the zeeos-release os-release strings.
mkdir -p "$desc/root/etc/xdg"
cat >"$desc/root/etc/xdg/kcm-about-distrorc" <<'EOF'
[General]
Name=ZeeOS
LogoPath=/usr/share/pixmaps/zeeos-logo.svg
Website=https://github.com/zeewolf121-rgb/zeeos
EOF
# Calamares installer config and zee-* modules (owned by installer-engineer); skipped while absent.
# The oem disk has no installer.
if [[ "$profile" == live ]]; then "$root/build/stage-installer.sh" "$root" "$desc/root"; fi
# Escape a value for use inside an XML attribute and as a sed replacement (| delimiter).
xml_esc() { local v="${1//&/&amp;}"; v="${v//\"/&quot;}"; printf '%s' "${v//</&lt;}"; }
xml_sed() { xml_esc "$1" | sed 's/[\\&|]/\\&/g'; }
# kiwi resolves file:// includes against its cwd, not the description dir: make the path absolute.
sed -i "s|<include from=\"file://|<include from=\"file://$(xml_sed "$desc")/|" "$desc/config.xml"
# Package source (ADR-0008). Default: the closure repo built from packages.lock is the ONLY repo.
# ZEEOS_UNPINNED=1 is a developer opt-out onto the live mirrors (CI and releases never set it).
lock="$src/packages.lock"
unpinned=0
if [[ "${ZEEOS_UNPINNED:-0}" == 1 ]]; then
  unpinned=1
  # shellcheck source=build/pin/lib.sh
  source "$root/build/pin/lib.sh"
  cp "$src/repos-unpinned.xml" "$desc/repos.xml"
  # A local `make rpms` result (unsigned, development only) joins the live mirrors.
  zdir=""; [[ ! -f "$out/zeeos/repodata/repomd.xml" ]] || zdir="$(xml_esc "$out/zeeos")"
  pin_inject_zeeos_repo "$desc/repos.xml" "$zdir"
  # Hold mode (build/pin/resolve.sh, #310): the current lock's closure outranks Fedora's repos.
  if [[ -n "${ZEEOS_HOLD_DIR:-}" ]]; then
    hold_block="$(printf '  <repository type="rpm-md" alias="zeeos-hold" priority="2" package_gpgcheck="false" repository_gpgcheck="false">\n    <source path="dir://%s"/>\n  </repository>' "$(xml_esc "$ZEEOS_HOLD_DIR")")"
    HB="$hold_block" awk '/<\/image>/ { print ENVIRON["HB"] } { print }' "$desc/repos.xml" >"$desc/repos.xml.new" && mv "$desc/repos.xml.new" "$desc/repos.xml"
  fi
  echo "WARNING: ZEEOS_UNPINNED=1: building from live Fedora mirrors; the output is NOT reproducible" >&2
else
  closure="${ZEEOS_CLOSURE_DIR:-$out/closure}"
  if [[ "${DRY_RUN:-0}" != 1 ]]; then
    if [[ "${ZEEOS_CLOSURE_REBUILD:-0}" == 1 ]]; then "$root/build/pin/fetch.sh" "$arch" "$closure"
    elif [[ -z "${ZEEOS_CLOSURE_DIR:-}" ]]; then "$root/build/pin/pull.sh" "$arch" "$closure"
    fi
    [[ -f "$closure/repodata/repomd.xml" ]] || { echo "no closure repo in $closure" >&2; exit 1; }
  fi
  # shellcheck source=build/pin/lib.sh
  source "$root/build/pin/lib.sh"
  zdir=""
  if pin_lock_has_zeeos "$lock"; then
    zdir="$closure/zeeos"
    if [[ "${DRY_RUN:-0}" != 1 ]]; then
      if [[ "${ZEEOS_CLOSURE_REBUILD:-0}" == 1 ]]; then
        # Explicit rebuild (ADR-0011): identities must match the lock; bytes may differ. Only the
        # locked files are staged into the closure.
        rm -rf "$out/rpms-rebuild" "$zdir"; mkdir -p "$zdir"
        ZEEOS_RPMS_CHECK=1 bash "$root/build/rpms/build.sh" "$arch" "$out/rpms-rebuild"
        while read -r n evra _; do cp "$out/rpms-rebuild/zeeos/$(pin_rpm_file "$n" "$evra")" "$zdir/"
        done < <(pin_lock_lines "$lock" zeeos-rebuild; pin_lock_lines "$lock" zeeos-rebuild-src)
        createrepo_c --quiet "$zdir"
        pin_verify_zeeos "$lock" "$zdir" identity-only || { echo "ZeeOS rebuild does not match $lock" >&2; exit 1; }
      else
        # Fail closed BEFORE kiwi: the zeeos-rebuild repo has no RPM signature check (ADR-0011 interim).
        pin_verify_zeeos "$lock" "$zdir" || { echo "ZeeOS RPMs in $zdir do not match $lock; refusing to build" >&2; exit 1; }
        [[ -f "$zdir/repodata/repomd.xml" ]] || { echo "no zeeos repo metadata in $zdir" >&2; exit 1; }
      fi
    fi
  fi
  sed "s|@CLOSURE_DIR@|$(xml_sed "$closure")|" "$src/repos-pinned.xml" >"$desc/repos.xml"
  [[ -z "$zdir" ]] || zdir="$(xml_esc "$zdir")"
  pin_inject_zeeos_repo "$desc/repos.xml" "$zdir"
fi
rm -f "$desc/repos-pinned.xml" "$desc/repos-unpinned.xml"
echo "staged description in $desc (SOURCE_DATE_EPOCH=$SOURCE_DATE_EPOCH, unpinned=$unpinned)"
[[ "${DRY_RUN:-0}" == 1 ]] && exit 0

if [[ "${ZEEOS_RESOLVE_ONLY:-0}" == 1 ]]; then
  # make pin-packages: install into a root only, then list it (same fields as kiwi's .packages).
  [[ "${ZEEOS_IN_CONTAINER:-0}" == 1 ]] || { echo "ZEEOS_RESOLVE_ONLY runs inside the build container" >&2; exit 2; }
  rm -rf "$out/resolve-root"
  # live (the default profile) is resolved exactly as before; oem needs its profile and disk type.
  if [[ "$profile" == oem ]]; then rprof=("${kprof[@]}" --type oem)
  elif [[ "$edition" != main ]]; then rprof=("${kprof[@]}")
  else rprof=(); fi
  kiwi-ng "${rprof[@]}" system prepare --description "$desc" --root "$out/resolve-root"
  rpm --root "$out/resolve-root" -qa --qf '%{NAME}|%{EPOCHNUM}|%{VERSION}|%{RELEASE}|%{ARCH}\n' >"$out/resolved.list"
  rm -rf "$out/resolve-root"
  exit 0
fi

if [[ "${ZEEOS_IN_CONTAINER:-0}" == 1 ]]; then run=(); else run=(sudo -E); fi
if [[ "$profile" == oem ]]; then ktype=oem; else ktype=iso; fi
# kiwi needs a target dir with xattrs and ACLs. A bind-mounted checkout on macOS (Podman machine, virtiofs)
# has neither, so the oem build runs on the container's own filesystem and the results are copied back.
ktarget="$out/image"
if [[ "$profile" == oem && "${ZEEOS_IN_CONTAINER:-0}" == 1 ]]; then ktarget="/var/tmp/zeeos-kiwi-$combo"; fi
rm -rf "$out/image" "$ktarget"
mkdir -p "$ktarget"
"${run[@]}" "$(command -v kiwi-ng)" "${kprof[@]}" --type "$ktype" system build \
  --description "$desc" --target-dir "$ktarget"
if [[ "$ktarget" != "$out/image" ]]; then
  mkdir -p "$out/image"
  # The image-root build tree stays behind; only the artifacts (raw disk, .packages, .verified, .channel) come back.
  find "$ktarget" -maxdepth 1 -type f -exec cp --sparse=always {} "$out/image/" \;
  rm -rf "$ktarget"
fi
# #348: a module named in either Calamares sequence must exist in the image, and a qtplugin needs its .so
# (kiwi leaves the finished root tree at <target>/build/image-root). Fails closed if the tree is gone.
if [[ "$profile" == live ]]; then
  imgroot="$(find "$out/image" -maxdepth 3 -type d -name image-root | head -1)"
  [[ -n "$imgroot" ]] || { echo "no image-root under $out/image: cannot check the Calamares modules" >&2; exit 1; }
  "$root/build/check-calamares-modules.sh" "$imgroot" || { echo "Calamares modules named in settings.conf are missing from the image" >&2; exit 1; }
fi
pk="$(find "$out/image" -name '*.packages' | head -1)"
[[ -n "$pk" ]] && sort "$pk" >"$out/packages.list"
# P2-1: Fedora branding must not ship in the image.
if grep -qE '^fedora-logos' "$out/packages.list" 2>/dev/null; then
  echo "Fedora branding package found in the image:" >&2
  grep -E '^fedora-logos' "$out/packages.list" >&2
  exit 1
fi
# Pinned builds must contain exactly the locked packages (identities; sha256 only matters at fetch).
if (( ! unpinned )); then
  # shellcheck source=build/pin/lib.sh
  source "$root/build/pin/lib.sh"
  # comm (coreutils), not diff: the build container has no diffutils. Both sides are LC_ALL=C sorted.
  # Lines: "-<identity>" only in the lock, "+<identity>" only in the image.
  LC_ALL=C comm -3 <(pin_lock_identities "$lock") <(pin_identities <"$out/packages.list") \
    | sed -e 's/^\t/+/' -e '/^+/!s/^/-/' >"$out/lock-vs-packages.diff"
  if [[ "$profile" == oem ]]; then
    # The oem disk is a subset of the ISO set (no live parts) plus its own packages. Every package
    # on the disk must be locked ("+" lines are unlocked and fatal); locked packages the disk leaves
    # out ("-" lines) are expected and only reported.
    if grep -q '^+' "$out/lock-vs-packages.diff"; then
      echo "oem disk has packages that are not in $lock:" >&2
      grep '^+' "$out/lock-vs-packages.diff" >&2
      exit 1
    fi
    echo "oem disk packages are all in packages.lock ($(grep -c '^-' "$out/lock-vs-packages.diff") locked packages are not on the disk)"
  else
    # The lock is the union of the live and oem sets (build/pin/resolve.sh). The identities that only
    # the oem disk installs are recorded in the lock header; the ISO may lack exactly those and nothing else.
    pin_combo_diff_ok "$lock" "$out/lock-vs-packages.diff" "$combo" || {
      echo "packages.list does not match $lock apart from the packages $combo leaves out (see $out/lock-vs-packages.diff):" >&2
      cat "$out/lock-vs-packages.diff" >&2
      exit 1
    }
  fi
  [[ "$profile" == oem ]] || echo "packages.list matches packages.lock ($(pin_lock_identities "$lock" | wc -l) packages, $(pin_lock_not_in "$lock" "$combo" | wc -l) not in $combo)"
fi
echo "packages on the image: $(wc -l <"$out/packages.list")"
if [[ "$profile" == oem ]]; then
  raw="$(find "$out/image" -name '*.raw' | head -1)"
  [[ -n "$raw" ]] || { echo "kiwi produced no raw disk" >&2; exit 1; }
  echo "DISK: $raw ($(stat -c %s "$raw") bytes apparent, $(du -k "$raw" | cut -f1) KiB allocated)"
  # GPT with an ESP and a root partition; Fedora's signed boot chain on the ESP.
  sfdisk -d "$raw" | tee "$out/partition-table.txt"
  grep -q 'label: gpt' "$out/partition-table.txt" || { echo "disk is not GPT" >&2; exit 1; }
  grep -qi 'C12A7328-F81F-11D2-BA4B-00A0C93EC93B' "$out/partition-table.txt" || { echo "no ESP partition" >&2; exit 1; }
  exit 0
fi
iso="$(find "$out/image" -name '*.iso' | head -1)"
[[ -n "$iso" ]] || { echo "kiwi produced no ISO" >&2; exit 1; }
size=$(stat -c %s "$iso")
echo "ISO: $iso ($size bytes)"
(( size < 4 * 1024 * 1024 * 1024 )) || { echo "ISO exceeds 4 GB" >&2; exit 1; }
# ADR-0017: the Security edition must stay under 1.9 GiB, below GitHub's 2 GiB release-asset cap.
if [[ "$edition" == security ]]; then
  (( size < 1900 * 1024 * 1024 )) || { echo "Security edition ISO exceeds its 1.9 GiB budget" >&2; exit 1; }
fi
xorriso -indev "$iso" -report_el_torito as_mkisofs | tee "$out/eltorito.txt"
# as_mkisofs lists the EFI boot image as an `-e` entry (platform 0xEF); the appended ESP
# partition shows up by its GPT type GUID, not by the word "efi".
grep -qiE '^-e |efi|28732ac11ff8d211ba4b00a0c93ec93b' "$out/eltorito.txt" \
  || { echo "no El Torito EFI entry" >&2; exit 1; }
grep -q 'isohybrid\|partition_offset\|appended_part_as_gpt' "$out/eltorito.txt" \
  || echo "WARNING: isohybrid markers not found in report" >&2
