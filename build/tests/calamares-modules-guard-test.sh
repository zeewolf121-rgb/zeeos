#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Fixture tests for build/check-calamares-modules.sh (#348) and stage-installer's handling of compiled
# modules. Needs no network, containers or rpm tools; it does NOT build the RPM (CI does, see build/README.md).
# Usage: build/tests/calamares-modules-guard-test.sh
# shellcheck disable=SC2015  # "A && ok || bad": ok and bad always succeed
set -uo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
guard="$root/build/check-calamares-modules.sh"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
pass=0; fail=0
ok()  { pass=$((pass + 1)); echo "ok   $1"; }
bad() { fail=$((fail + 1)); echo "FAIL $1"; }
expect() {   # expect <pass|fail> <name> <command...>
  local want="$1" name="$2" got; shift 2
  if "$@" >"$tmp/out" 2>&1; then got=pass; else got=fail; fi
  if [[ "$got" == "$want" ]]; then ok "$name"; else bad "$name (wanted $want)"; sed 's/^/     /' "$tmp/out"; fi
}
has_msg() { grep -q "$1" "$tmp/out"; }

# mkroot <dir>: an image root with a stock qtplugin view module (lib64), a python job and our compiled one.
mkroot() {
  local r="$1" m="$1/usr/lib64/calamares/modules" z="$1/usr/lib/calamares/modules"
  rm -rf "$r"; mkdir -p "$m/welcome" "$m/shellprocess" "$z/zee-summary" "$r/etc/calamares" "$r/usr/share/zeeos/autoinstall"
  printf -- '---\ntype: "view"\nname: "welcome"\ninterface: "qtplugin"\nload: "libcalamares_viewmodule_welcome.so"\n' >"$m/welcome/module.desc"
  : >"$m/welcome/libcalamares_viewmodule_welcome.so"
  printf -- '---\ntype: "job"\nname: "shellprocess"\ninterface: "qtplugin"\nload: "libcalamares_job_shellprocess.so"\n' >"$m/shellprocess/module.desc"
  : >"$m/shellprocess/libcalamares_job_shellprocess.so"
  cp "$root/installer/modules/zee-summary/module.desc" "$z/zee-summary/module.desc"
  : >"$z/zee-summary/libcalamares_viewmodule_zee-summary.so"
  printf -- '---\nmodules-search: [ local, /usr/lib/calamares/modules ]\ninstances:\n  - id: x\n    module: shellprocess\nsequence:\n  - show:\n      - welcome   # first\n      - zee-summary\n  - exec:\n      - shellprocess@x\nbranding: zeeos\n' >"$r/etc/calamares/settings.conf"
  printf -- '---\nsequence:\n  - exec:\n      - shellprocess@x\n' >"$r/usr/share/zeeos/autoinstall/settings.conf"
}

mkroot "$tmp/r1"
expect pass "complete image passes" "$guard" "$tmp/r1"
has_msg "4 module(s)" && ok "counts 3 interactive + 1 unattended modules" || bad "module count"

mkroot "$tmp/r2"; rm "$tmp/r2/usr/lib/calamares/modules/zee-summary/libcalamares_viewmodule_zee-summary.so"
expect fail "missing zee-summary .so fails the build" "$guard" "$tmp/r2"
has_msg "qtplugin module 'zee-summary'" && ok "message names the module" || bad "message names the module"

mkroot "$tmp/r3"; rm -r "$tmp/r3/usr/lib/calamares/modules/zee-summary"
expect fail "module with no module.desc fails" "$guard" "$tmp/r3"

mkroot "$tmp/r4"; rm "$tmp/r4/usr/lib64/calamares/modules/shellprocess/libcalamares_job_shellprocess.so"
expect fail "missing .so of a module only the unattended sequence names fails" "$guard" "$tmp/r4"
has_msg "autoinstall/settings.conf" && ok "message names the unattended file" || bad "message names the unattended file"

mkroot "$tmp/r5"; rm "$tmp/r5/usr/share/zeeos/autoinstall/settings.conf"
expect pass "absent unattended settings.conf is skipped" "$guard" "$tmp/r5"

# The real module.desc must keep the .so name the RPM produces.
grep -q '^load: "libcalamares_viewmodule_zee-summary.so"$' "$root/installer/modules/zee-summary/module.desc" \
  && ok "zee-summary module.desc loads libcalamares_viewmodule_zee-summary.so" || bad "zee-summary module.desc load name"

# stage-installer leaves compiled modules (CMakeLists.txt) to their RPM and still stages Python/QML ones.
fake="$tmp/repo"; mkdir -p "$fake/installer/modules/zee-compiled" "$fake/installer/modules/zee-py"
: >"$fake/installer/modules/zee-compiled/CMakeLists.txt"; : >"$fake/installer/modules/zee-compiled/module.desc"
: >"$fake/installer/modules/zee-py/module.desc"
expect pass "stage-installer runs on a fixture repo" bash "$root/build/stage-installer.sh" "$fake" "$tmp/img"
[[ ! -e "$tmp/img/usr/lib/calamares/modules/zee-compiled" ]] && ok "compiled module is not staged" || bad "compiled module was staged"
[[ -f "$tmp/img/usr/lib/calamares/modules/zee-py/module.desc" ]] && ok "python module is still staged" || bad "python module not staged"

echo "$pass passed, $fail failed"
((fail == 0))
