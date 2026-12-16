#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Sourced by vm/boot-test.sh and vm/install-test.sh: the guest marker protocol of docs/phases/phase-5.md
# (ZEEOS_SECUREBOOT, ZEEOS_HARDENING_CHECK/_OK/_FAIL). Bash 3.2 safe: no associative arrays, no mapfile.
# Without the ZEEOS_HARDENING_CHECK announce the harness checks nothing new.

# sb_guest LOG -> on | off | unreported (first "ZEEOS_SECUREBOOT enabled=<0|1>" line)
sb_guest() {
  case $(grep -aom1 '^ZEEOS_SECUREBOOT enabled=[01]' "$1" 2>/dev/null | sed 's/.*=//' || true) in
    1) echo on;; 0) echo off;; *) echo unreported;;
  esac
}

# hardening_wait LOG SECONDS PID: block until an OK or FAIL line shows up, the timeout runs out, or PID is gone.
hardening_wait() {
  local t=$SECONDS
  while (( SECONDS - t < $2 )); do
    grep -aq -e '^ZEEOS_HARDENING_OK' -e '^ZEEOS_HARDENING_FAIL' "$1" 2>/dev/null && return 0
    kill -0 "$3" 2>/dev/null || return 1
    sleep 2
  done
  return 1
}

# hardening_state LOG WAITED(0|1) -> none | ok | fail | timeout | unchecked
#   fail      a ZEEOS_HARDENING_FAIL line (wins over OK, announce or not)
#   ok        a ZEEOS_HARDENING_OK line
#   timeout   announced, no OK, and the caller waited (WAITED=1)
#   unchecked announced, no OK, caller did not wait (the boot had already failed)
#   none      no announce: nothing is checked
hardening_state() {
  if grep -aq '^ZEEOS_HARDENING_FAIL' "$1" 2>/dev/null; then echo fail
  elif grep -aq '^ZEEOS_HARDENING_OK' "$1" 2>/dev/null; then echo ok
  elif grep -aq '^ZEEOS_HARDENING_CHECK' "$1" 2>/dev/null; then
    if [ "$2" = 1 ]; then echo timeout; else echo unchecked; fi
  else echo none; fi
}

# hardening_msg STATE LOG -> human text for a junit failure
hardening_msg() {
  case $1 in
    fail) grep -aom1 '^ZEEOS_HARDENING_FAIL.*' "$2" | tr -d '\r' || true;;
    timeout) echo "ZEEOS_HARDENING_CHECK announced but no ZEEOS_HARDENING_OK";;
  esac
}

# hardening_worst A B -> the more serious of two states (fail > timeout > ok > unchecked > none)
hardening_worst() {
  local s
  for s in fail timeout ok unchecked none; do
    if [ "$1" = "$s" ] || [ "$2" = "$s" ]; then echo "$s"; return 0; fi
  done
  echo none
}

# --- Phase-6 marker protocol (docs/phases/phase-6.md): ZEEOS_BRANDING_*, ZEEOS_FIRSTRUN_*, idle RAM ---------------------
# Same shape as the hardening check: the CHECK announce makes the harness wait for an OK; no announce, nothing checked.
# PREFIX is BRANDING or FIRSTRUN.

# marker_wait PREFIX LOG SECONDS PID: block until an OK or FAIL line shows up, the timeout runs out, or PID is gone.
marker_wait() {
  local t=$SECONDS
  while (( SECONDS - t < $3 )); do
    grep -aq -e "^ZEEOS_$1_OK" -e "^ZEEOS_$1_FAIL" "$2" 2>/dev/null && return 0
    kill -0 "$4" 2>/dev/null || return 1
    sleep 2
  done
  return 1
}

# marker_state PREFIX LOG WAITED(0|1) [EXPECT...] -> none | ok | fail | timeout | unchecked
#   fail      a _FAIL line (wins over OK), or an OK line that lacks one of the EXPECT words (e.g. plymouth=zeeos)
#   ok        an OK line carrying every EXPECT word
#   timeout   announced, no OK, and the caller waited (WAITED=1)
#   unchecked announced, no OK, caller did not wait (the boot had already failed)
#   none      no announce: nothing is checked
marker_state() {
  local p=$1 log=$2 waited=$3 line w; shift 3
  if grep -aq "^ZEEOS_${p}_FAIL" "$log" 2>/dev/null; then echo fail; return 0; fi
  line=$(grep -aom1 "^ZEEOS_${p}_OK.*" "$log" 2>/dev/null | tr -d '\r' || true)
  if [ -n "$line" ]; then
    for w in "$@"; do
      case " $line " in *" $w "*) ;; *) echo fail; return 0;; esac
    done
    echo ok; return 0
  fi
  if grep -aq "^ZEEOS_${p}_CHECK" "$log" 2>/dev/null; then
    if [ "$waited" = 1 ]; then echo timeout; else echo unchecked; fi
  else echo none; fi
}

# marker_msg PREFIX STATE LOG [EXPECT...] -> human text for a junit failure
marker_msg() {
  local p=$1 st=$2 log=$3 line w; shift 3
  case $st in
    timeout) echo "ZEEOS_${p}_CHECK announced but no ZEEOS_${p}_OK";;
    fail)
      line=$(grep -aom1 "^ZEEOS_${p}_FAIL.*" "$log" | tr -d '\r' || true)
      if [ -z "$line" ]; then
        line=$(grep -aom1 "^ZEEOS_${p}_OK.*" "$log" | tr -d '\r' || true)
        for w in "$@"; do case " $line " in *" $w "*) ;; *) line="$line (missing $w)";; esac; done
      fi
      echo "$line";;
  esac
}

# The branding OK line must show the ZeeOS plymouth theme, SDDM theme and os-release name (logo= is only recorded).
BRANDING_EXPECT=(plymouth=zeeos sddm=zeeos os=ZeeOS)
branding_state() { marker_state BRANDING "$1" "$2" "${BRANDING_EXPECT[@]}"; }
branding_msg() { marker_msg BRANDING "$1" "$2" "${BRANDING_EXPECT[@]}"; }
# firstrun_state LOG WAITED [EXPECT...]: EXPECT words come from the test preset (layout=hybrid theme=dark accent=#rrggbb).
firstrun_state() { local l=$1 w=$2; shift 2; marker_state FIRSTRUN "$l" "$w" ${1+"$@"}; }
firstrun_msg() { local s=$1 l=$2; shift 2; marker_msg FIRSTRUN "$s" "$l" ${1+"$@"}; }
# branding_logo LOG -> present | missing | n/a (recorded in junit only)
branding_logo() {
  local v; v=$(grep -aom1 '^ZEEOS_BRANDING_OK .*' "$1" 2>/dev/null | grep -o 'logo=[a-z]*' | cut -d= -f2 || true)
  echo "${v:-n/a}"
}

# Idle RAM (MISSION section 6: under 1.2 GB). ZEEOS_MEM total_kb=<n> available_kb=<n> used_kb=<n> is printed at
# desktop-ready. idle_ram_mb LOG -> used_kb in MiB (integer), empty when the guest printed no ZEEOS_MEM.
# MAX_IDLE_MB (default 1200, a little under 1.2 GiB) is the limit: used >= MAX_IDLE_MB fails.
idle_ram_mb() {
  local kb; kb=$(grep -aom1 '^ZEEOS_MEM .*' "$1" 2>/dev/null | grep -o 'used_kb=[0-9]*' | cut -d= -f2 || true)
  [ -z "$kb" ] || echo $((kb / 1024))
}
# mem_state LOG -> none (no ZEEOS_MEM) | ok | over
mem_state() {
  local mb; mb=$(idle_ram_mb "$1")
  if [ -z "$mb" ]; then echo none
  elif [ "$mb" -ge "${MAX_IDLE_MB:-1200}" ]; then echo over
  else echo ok; fi
}
mem_msg() { echo "idle RAM $(idle_ram_mb "$1") MB, limit ${MAX_IDLE_MB:-1200} MB (MISSION section 6)"; }

# --- OEM disk (vm/oem-boot-test.sh, #277) -----------------------------------------------------------------------
# The raw oem disk has no user until the plasma-setup wizard runs (no default passwords, docs/phases/phase-5.md), so
# there is no ZEEOS_DESKTOP_READY. The markers below are what the stock Fedora kernel and systemd print on the
# serial console (no ZeeOS unit is needed). Matched on a copy of the log with ANSI colour and CR removed.
# Name|extended regex. All must appear. Order is not checked.
OEM_MARKERS='kernel|Linux version
rootfs|^Welcome to .*!
multi-user|Reached target .*multi-user\.target
plasma-setup|Finished .*plasma-setup\.service
sddm|Started .*sddm\.service
graphical|Reached target .*graphical\.target
wizard-session|Started .*Session [0-9]+ of User plasma-setup'

# oem_clean IN OUT: strip ANSI escapes and CR (systemd colours its console output).
oem_clean() { LC_ALL=C sed -e $'s/\033\\[[0-9;?]*[a-zA-Z]//g' -e 's/\r//g' "$1" > "$2" 2>/dev/null || : > "$2"; }

# oem_missing CLEANLOG -> names of the OEM markers not (yet) seen, one per line
oem_missing() {
  local line
  while IFS= read -r line; do
    grep -aqE -- "${line#*|}" "$1" 2>/dev/null || echo "${line%%|*}"
  done <<<"$OEM_MARKERS"
}

# oem_failed CLEANLOG -> first systemd "[FAILED]" line, kernel panic or frozen PID 1, if any
oem_failed() { grep -aE -m1 -e '\[FAILED\]' -e 'Kernel panic' -e 'Freezing execution' "$1" 2>/dev/null | cut -c1-200 || true; }

# oem_wizard_ended CLEANLOG -> the first line showing the first-boot session did not survive, if any: a core dump
# (audit type=1701) or a stopped user manager (audit type=1131 unit=user@<uid>). The kernel audit lines are
# rate-limited, so absence proves nothing; presence is a failure. Checked after the SETTLE delay.
oem_wizard_ended() { grep -aE -m1 -e 'audit: type=1701 ' -e 'audit: type=1131 .*unit=user@[0-9]+' "$1" 2>/dev/null | cut -c1-220 || true; }
