# SPDX-License-Identifier: GPL-3.0-or-later
"""Calamares job: apply the unattended CI preset to the target (P4-9, #181).

Only in the unattended sequence and only while /run/zeeos-autoinstall/preset.json exists. Creates
the preset user (wheel, password from the preset via chpasswd stdin, never on a command line or in
the log) and installs the test-only first-boot marker unit (zeeos-install-markers), which prints
ZEEOS_BOOTMENU, ZEEOS_ROOTFS and ZEEOS_DESKTOP_READY on the installed system, plus a drop-in that lets
the hardening check run there (ZEEOS_HARDENING_*). With branding_check=1 it adds the same drop-in for the branding
check (ZEEOS_BRANDING_*, #338); with firstrun_check=1 it writes the wizard preset (layout/theme/accent only) to
etc/zeeos/firstrun-preset.conf for the first-run wizard's --preset run (#329). Interactive installs never run this
job, so they get none of it. The preset's optional console= value goes to
globalstorage `zeeConsole` for zee-bootmenu (serial console on the installed system, #250). Writes only inside the target root, no disk
device. Dry run: globalstorage `zeeDryRun` true, or ZEE_DRY_RUN=1.
"""

from __future__ import annotations

import json
import os
import shutil
import subprocess
from pathlib import Path

import libcalamares  # provided by Calamares at runtime

RUN = Path("/run/zeeos-autoinstall")
FIRSTBOOT = Path("/usr/share/zeeos/autoinstall/firstboot")
UNIT = "zeeos-install-markers.service"
SCRIPT = "zeeos-install-markers"
# The hardening check (security/overlay) is enabled in the image but conditioned to live boots. On a test install the
# installed system runs it too, so CI sees ZEEOS_HARDENING_OK ... autoupdate=on (Phase 5 exit check 2, #321): an empty
# ConditionKernelCommandLine= resets the unit's condition list.
HARDENING_DROPIN = "etc/systemd/system/zeeos-hardening-check.service.d/50-zeeos-test-preset.conf"
# Same reset for the branding check (desktop/, #331), but only when the preset asks for it (branding_check=1, #338):
# vm/install-test.sh sends the key only with PHASE6_PRESET=1, and once the guest announces ZEEOS_BRANDING_CHECK the
# harness fails the cell without ZEEOS_BRANDING_OK, so presets without the key must not turn it on.
BRANDING_DROPIN = "etc/systemd/system/zeeos-branding-check.service.d/50-zeeos-test-preset.conf"
DROPIN_BODY = "[Unit]\nConditionKernelCommandLine=\n"
# Wizard preset for the first-run wizard's unattended run (`--preset <file>`, P6-5/#329): key=value lines
# layout=, theme=, accent=, already validated by zeeos-autoinstall. Nothing else from the preset goes in here.
FIRSTRUN_PRESET = "etc/zeeos/firstrun-preset.conf"


def pretty_name() -> str:
    return "Applying the unattended preset"


def fail(reason: str):
    try:
        (RUN / "fail").write_text(f"autopreset: {reason}\n")
    except OSError:
        pass
    return ("Unattended preset failed", reason)


def chroot(root: str, argv: list[str], dry: bool, stdin: str | None = None) -> None:
    libcalamares.utils.debug("zee-autopreset: chroot " + " ".join(argv) + (" (dry run)" if dry else ""))
    if dry:
        return
    r = subprocess.run(["chroot", root, *argv], input=stdin, capture_output=True, text=True)
    if r.returncode:
        raise RuntimeError(f"{argv[0]} failed: {(r.stderr or r.stdout).strip()[:200]}")


FILE_CONTEXTS = "/etc/selinux/targeted/contexts/files/file_contexts"


def relabel(root: str, rel_paths: list[str], dry: bool) -> None:
    """SELinux-relabel files inside the target with the host's setfiles (same image, same policy)."""
    paths = [os.path.join(root, p) for p in rel_paths if os.path.lexists(os.path.join(root, p))]
    libcalamares.utils.debug("zee-autopreset: setfiles " + " ".join(rel_paths) + (" (dry run)" if dry else ""))
    if dry or not paths:
        return
    r = subprocess.run(["setfiles", "-F", "-r", root, FILE_CONTEXTS, *paths], capture_output=True, text=True)
    if r.returncode:
        raise RuntimeError(f"setfiles failed: {(r.stderr or r.stdout).strip()[:200]}")


def write_file(root: str, rel: str, text: str) -> None:
    """Write one 0644 file inside the target root, creating its directory."""
    path = Path(root, rel)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text)
    os.chmod(path, 0o644)


def run():
    gs = libcalamares.globalstorage
    dry = bool(gs.value("zeeDryRun")) or os.environ.get("ZEE_DRY_RUN") == "1"
    root = gs.value("rootMountPoint")
    if not root:
        return fail("rootMountPoint is not set")
    try:
        preset = json.loads((RUN / "preset.json").read_text())
    except (OSError, ValueError):
        return fail("no unattended preset; this job only runs from zeeos-autoinstall")
    user = preset["user"]
    branding = preset.get("branding_check") == "1"
    firstrun = preset.get("firstrun_check") == "1"
    libcalamares.utils.debug(f"zee-autopreset: branding_check={int(branding)} firstrun_check={int(firstrun)}"
                             + (" (dry run)" if dry else ""))
    if preset.get("console"):
        gs.insert("zeeConsole", preset["console"])  # checked by zeeos-autoinstall and zee-bootmenu
    try:
        chroot(root, ["useradd", "-m", "-U", "-G", "wheel", "-s", "/bin/bash", user], dry)
        # useradd writes these files etc_t, so chpasswd (passwd_t) is denied writing them (seen
        # live). Relabel them from the host: restorecon inside the chroot is a silent no-op (no
        # /sys/fs/selinux there, so libselinux thinks SELinux is off).
        relabel(root, ["etc/passwd", "etc/shadow", "etc/group", "etc/gshadow"], dry)
        chroot(root, ["chpasswd"], dry, stdin=f"{user}:{preset['password']}\n")
        if not dry:
            Path(root, "etc/hostname").write_text("zeeos-autoinstall\n")
            dst_unit = Path(root, "usr/lib/systemd/system", UNIT)
            dst_bin = Path(root, "usr/libexec", SCRIPT)
            shutil.copy(FIRSTBOOT / UNIT, dst_unit)
            shutil.copy(FIRSTBOOT / SCRIPT, dst_bin)
            os.chmod(dst_unit, 0o644)
            os.chmod(dst_bin, 0o755)
            write_file(root, HARDENING_DROPIN, "# Test preset only (zee-autopreset, #321): run the hardening check on "
                       "the installed system.\n" + DROPIN_BODY)
            if branding:
                write_file(root, BRANDING_DROPIN, "# Test preset only (zee-autopreset, #338): run the branding check on "
                           "the installed system.\n" + DROPIN_BODY)
            if firstrun:
                write_file(root, FIRSTRUN_PRESET, "# Test preset only (zee-autopreset, #338): first-run wizard preset.\n"
                           f"layout={preset['firstrun_layout']}\ntheme={preset['firstrun_theme']}\n"
                           f"accent={preset['firstrun_accent']}\n")
        relabel(root, [os.path.dirname(HARDENING_DROPIN), HARDENING_DROPIN], dry)
        if branding:
            relabel(root, [os.path.dirname(BRANDING_DROPIN), BRANDING_DROPIN], dry)
        if firstrun:
            relabel(root, [os.path.dirname(FIRSTRUN_PRESET), FIRSTRUN_PRESET], dry)
        chroot(root, ["systemctl", "enable", UNIT], dry)
    except (OSError, RuntimeError, KeyError) as e:
        return fail(str(e))
    return None
