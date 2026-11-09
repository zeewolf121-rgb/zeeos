#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Build-time guard (#348): every module named in the image's Calamares sequences must exist in the image,
# and a qtplugin module must have its .so next to its module.desc. Calamares refuses to start otherwise
# (a settings.conf that shows zee-summary with no libcalamares_viewmodule_zee-summary.so is a dead installer).
# Checks <root>/etc/calamares/settings.conf and <root>/usr/share/zeeos/autoinstall/settings.conf, skipping a
# file that is absent. Module dirs searched: usr/lib64, usr/lib (the `local` dirs) and etc/calamares/modules.
# Usage: build/check-calamares-modules.sh <image-root>
set -euo pipefail
root="${1:?usage: check-calamares-modules.sh <image-root>}"
[[ -d "$root" ]] || { echo "check-calamares-modules: no image root $root" >&2; exit 2; }

# Module names (instance suffix removed) of every `- name` entry under the top-level `sequence:` key.
sequence_modules() {
  awk '
    /^sequence:/ { in_seq = 1; next }
    in_seq && /^[^[:space:]#-]/ { in_seq = 0 }
    in_seq && /^[[:space:]]+-[[:space:]]+[A-Za-z0-9_.@-]+[[:space:]]*(#.*)?$/ {
      sub(/^[[:space:]]+-[[:space:]]+/, ""); sub(/[[:space:]]*(#.*)?$/, ""); sub(/@.*/, ""); print
    }' "$1" | LC_ALL=C sort -u
}
# desc_value <module.desc> <key>: the value of a top-level `key: "value"` line, quotes removed.
desc_value() {
  sed -n -E "s/^$2:[[:space:]]*[\"']?([^\"'#]*[^\"'#[:space:]])[\"']?[[:space:]]*(#.*)?\$/\\1/p" "$1" | head -1
}

rc=0 checked=0
for conf in etc/calamares/settings.conf usr/share/zeeos/autoinstall/settings.conf; do
  if [[ ! -f "$root/$conf" ]]; then echo "check-calamares-modules: SKIP /$conf (not in the image)"; continue; fi
  n=0
  while IFS= read -r mod; do
    [[ -n "$mod" ]] || continue
    dir=""
    for d in usr/lib64/calamares/modules usr/lib/calamares/modules etc/calamares/modules; do
      if [[ -f "$root/$d/$mod/module.desc" ]]; then dir="$root/$d/$mod"; break; fi
    done
    if [[ -z "$dir" ]]; then
      echo "check-calamares-modules: /$conf names module '$mod' but the image has no <modules>/$mod/module.desc" >&2
      rc=1; continue
    fi
    iface="$(desc_value "$dir/module.desc" interface)"
    if [[ "$iface" == qtplugin ]]; then
      load="$(desc_value "$dir/module.desc" load)"
      if [[ -z "$load" || ! -f "$dir/$load" ]]; then
        echo "check-calamares-modules: /$conf names qtplugin module '$mod' but ${dir#"$root"}/${load:-<no load: in module.desc>} is missing" >&2
        rc=1; continue
      fi
    fi
    n=$((n + 1))
  done < <(sequence_modules "$root/$conf")
  if [[ "$n" == 0 && "$rc" == 0 ]]; then echo "check-calamares-modules: /$conf names no modules" >&2; rc=1; fi
  checked=$((checked + n))
done
if (( rc )); then echo "check-calamares-modules: FAILED" >&2; exit 1; fi
echo "check-calamares-modules: $checked module(s) named in the sequences are present (qtplugin .so files checked)"
