# SPDX-License-Identifier: GPL-3.0-or-later
"""Tests for the unattended runner and the first-boot marker script (P4-9, #181). No disk is
opened and Calamares never runs: the runner is exercised in --dry-run mode on a preset file."""

import importlib.machinery
import importlib.util
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parents[2] / "autoinstall"
RUNNER = HERE / "zeeos-autoinstall"
MARKERS = HERE / "firstboot" / "zeeos-install-markers"

loader = importlib.machinery.SourceFileLoader("zeeos_autoinstall", str(RUNNER))
spec = importlib.util.spec_from_loader("zeeos_autoinstall", loader)
ai = importlib.util.module_from_spec(spec)
loader.exec_module(ai)

GOOD = b"case=erase\nuser=zee\npassword=pw1\nluks_passphrase=lp\n"
# Byte-exact copy of what vm/install-test.sh writes with PHASE6_PRESET=1 (#330/#336), defaults included.
PHASE6 = (b"case=erase\nuser=zee\npassword=pw1\nluks_passphrase=lp\nconsole=tty0 ttyS0,115200\n"
          b"branding_check=1\nfirstrun_check=1\nfirstrun_layout=hybrid\nfirstrun_theme=dark\n"
          b"firstrun_accent=#3584e4\n")
FIRSTRUN = b"firstrun_check=1\nfirstrun_layout=hybrid\nfirstrun_theme=dark\nfirstrun_accent=#3584e4\n"


class WriteAll(unittest.TestCase):
    """A full tty buffer (EAGAIN) or a short write must not drop a marker line (CI: a lost
    ZEEOS_INSTALL_FAIL after dump_log made a correct refusal look like a crash)."""

    def test_retries_eagain_and_short_writes(self):
        calls, out = [], bytearray()
        real = ai.os.write

        def fake(fd, data):
            calls.append(len(data))
            if len(calls) == 1:
                raise BlockingIOError
            n = min(4, len(data))  # short writes
            out.extend(data[:n])
            return n
        ai.os.write = fake
        try:
            ai.write_all(99, b"ZEEOS_INSTALL_FAIL x\r\n")
        finally:
            ai.os.write = real
        self.assertEqual(bytes(out), b"ZEEOS_INSTALL_FAIL x\r\n")
        self.assertGreater(len(calls), 2)

    def test_gives_up_after_timeout(self):
        real = ai.os.write

        def full(fd, data):
            raise BlockingIOError
        ai.os.write = full
        try:
            with self.assertRaises(BlockingIOError):
                ai.write_all(99, b"x", timeout=0.1)
        finally:
            ai.os.write = real


class CalamaresConfigDir(unittest.TestCase):
    """`calamares -c DIR` makes DIR the app-data dir, and Calamares 3.3.14 aborts without DIR/qml."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        t = Path(self.tmp.name)
        self.saved = (ai.RUN, ai.SHARE, ai.QML)
        ai.RUN, ai.SHARE, ai.QML = t / "run", t / "share", t / "qml"
        ai.SHARE.mkdir()
        (ai.SHARE / "settings.conf").write_text("sequence: []\n")

    def tearDown(self):
        ai.RUN, ai.SHARE, ai.QML = self.saved
        self.tmp.cleanup()

    def test_missing_qml_is_a_setup_problem(self):
        self.assertTrue(any("qml" in p for p in ai.setup_problems()))

    def test_config_dir_links_packaged_qml(self):
        ai.QML.mkdir()
        cfg = ai.config_dir()
        self.assertTrue((cfg / "qml").is_symlink())
        self.assertEqual((cfg / "qml").resolve(), ai.QML.resolve())
        self.assertTrue((cfg / "settings.conf").is_file())
        self.assertFalse(any("qml" in p for p in ai.setup_problems()))


class Preset(unittest.TestCase):
    def test_nul_padded(self):
        p = ai.parse_preset(GOOD + b"\0" * 4096 + b"case=luks\n")
        self.assertEqual(p, {"case": "erase", "user": "zee", "password": "pw1", "luks_passphrase": "lp"})

    def test_value_keeps_equals_signs(self):
        self.assertEqual(ai.parse_preset(b"case=erase\nuser=zee\npassword=a=b\n")["password"], "a=b")

    def test_rejects(self):
        bad = {
            "unknown key (e.g. a skip switch)": GOOD + b"skip=zee-preflight\n",
            "repeated key": GOOD + b"case=luks\n",
            "no case": b"user=zee\npassword=x\n",
            "bad case": b"case=wipe\nuser=zee\npassword=x\n",
            "root user": b"case=erase\nuser=root\npassword=x\n",
            "liveuser": b"case=erase\nuser=liveuser\npassword=x\n",
            "luks without passphrase": b"case=luks\nuser=zee\npassword=x\n",
            "not utf-8": b"case=erase\nuser=\xff\npassword=x\n",
            "empty disk": b"\0" * 1024,
            "console: unknown tty": GOOD + b"console=ttyUSB0\n",
            "console: extra kernel argument": GOOD + b"console=ttyS0 init=/bin/sh\n",
            "console: shell metacharacters": GOOD + b"console=ttyS0;reboot\n",
            "console: empty": GOOD + b"console=\n",
            "console: given twice": GOOD + b"console=ttyS0\nconsole=tty0\n",
        }
        for why, raw in bad.items():
            with self.subTest(why), self.assertRaises(ai.PresetError):
                ai.parse_preset(raw)

    def test_console_optional(self):
        self.assertNotIn("console", ai.parse_preset(GOOD))
        for c in ("tty0 ttyS0,115200", "tty0 ttyAMA0,115200", "ttyS0"):
            with self.subTest(c):
                self.assertEqual(ai.parse_preset(GOOD + f"console={c}\n".encode())["console"], c)

    def test_phase6_harness_preset(self):
        p = ai.parse_preset(PHASE6 + b"\0" * 4096)
        self.assertEqual({k: p[k] for k in ai.KEYS[5:]}, {
            "branding_check": "1", "firstrun_check": "1", "firstrun_layout": "hybrid",
            "firstrun_theme": "dark", "firstrun_accent": "#3584e4"})
        self.assertEqual(p["console"], "tty0 ttyS0,115200")

    def test_phase6_keys_optional(self):
        p = ai.parse_preset(GOOD)
        for k in ai.KEYS[5:]:
            self.assertNotIn(k, p)
        self.assertEqual(ai.parse_preset(GOOD + b"branding_check=1\n")["branding_check"], "1")

    def test_phase6_all_values(self):
        for layout in ("hybrid", "windows", "mac"):
            for theme in ("light", "dark", "auto"):
                raw = GOOD + (f"firstrun_check=1\nfirstrun_layout={layout}\nfirstrun_theme={theme}\n"
                              "firstrun_accent=#00ff7a\n").encode()
                with self.subTest(layout=layout, theme=theme):
                    p = ai.parse_preset(raw)
                    self.assertEqual((p["firstrun_layout"], p["firstrun_theme"]), (layout, theme))

    def test_phase6_rejects(self):
        fr = FIRSTRUN.replace
        bad = {
            "branding_check=0": GOOD + b"branding_check=0\n",
            "branding_check=yes": GOOD + b"branding_check=yes\n",
            "branding_check empty": GOOD + b"branding_check=\n",
            "branding_check given twice": GOOD + b"branding_check=1\nbranding_check=1\n",
            "firstrun_check=true": GOOD + fr(b"firstrun_check=1", b"firstrun_check=true"),
            "layout unknown": GOOD + fr(b"=hybrid", b"=gnome"),
            "layout wrong case": GOOD + fr(b"=hybrid", b"=Hybrid"),
            "layout with trailing space": GOOD + fr(b"=hybrid", b"=hybrid "),
            "theme unknown": GOOD + fr(b"=dark", b"=black"),
            "accent uppercase": GOOD + fr(b"#3584e4", b"#3584E4"),
            "accent short": GOOD + fr(b"#3584e4", b"#358"),
            "accent no hash": GOOD + fr(b"#3584e4", b"3584e4"),
            "accent too long": GOOD + fr(b"#3584e4", b"#3584e4ff"),
            "accent not hex": GOOD + fr(b"#3584e4", b"#3584g4"),
            "accent shell metacharacters": GOOD + fr(b"#3584e4", b"#3584e4;reboot"),
            "accent empty": GOOD + fr(b"#3584e4", b""),
            "firstrun_check without the wizard preset": GOOD + b"firstrun_check=1\n",
            "firstrun_check without accent": GOOD + fr(b"firstrun_accent=#3584e4\n", b""),
            "wizard preset without firstrun_check": GOOD + fr(b"firstrun_check=1\n", b""),
            "layout alone": GOOD + b"firstrun_layout=hybrid\n",
            "unknown phase-6-looking key": GOOD + b"firstrun_privacy=strict\n",
            "oem case (no reader on the oem disk)": b"case=oem\nuser=zee\npassword=x\nbranding_check=1\n",
        }
        for why, raw in bad.items():
            with self.subTest(why), self.assertRaises(ai.PresetError):
                ai.parse_preset(raw)

    def test_marker_case(self):
        self.assertEqual(ai.marker_case("refuse-bitlocker"), "refuse")
        self.assertEqual(ai.marker_case("luks"), "luks")

    def test_all_plan_cases_accepted(self):
        for c in ("erase", "luks", "alongside", "refuse-bitlocker", "refuse-hibernated"):
            ai.parse_preset(f"case={c}\nuser=zee\npassword=x\nluks_passphrase=y\n".encode())


def exec_jobs(settings: Path) -> list[str]:
    """The exec-phase job names of a Calamares settings.conf, in order (no YAML parser needed)."""
    jobs, in_exec = [], False
    for line in settings.read_text().splitlines():
        if line.startswith("  - "):
            in_exec = line.strip() == "- exec:"
        elif in_exec and line.startswith("      - "):
            jobs.append(line.strip()[2:])
    return jobs


class Sequence(unittest.TestCase):
    def test_disk_jobs_match_interactive(self):
        """The disk and boot jobs of the interactive install also run unattended, in the same
        order, with zee-preflight first and zee-autodone last."""
        unattended = exec_jobs(HERE / "settings.conf")
        interactive = exec_jobs(HERE.parent / "calamares" / "settings.conf")
        shared = ("mount", "unpackfs", "fstab", "dracut", "zee-espbackup", "zee-bootloader@zeeos",
                  "zee-bootmenu", "umount")
        self.assertEqual([j for j in interactive if j in shared], list(shared))
        self.assertEqual([j for j in unattended if j in shared], list(shared))
        self.assertEqual(unattended[0], "zee-preflight")
        self.assertEqual(unattended[-1], "zee-autodone")


class DryRun(unittest.TestCase):
    def run_runner(self, raw):
        with tempfile.NamedTemporaryFile() as f:
            f.write(raw)
            f.flush()
            env = dict(os.environ, ZEE_AUTOINSTALL_DEV=f.name)
            return subprocess.run([sys.executable, "-I", str(RUNNER), "--dry-run"], env=env,
                                  capture_output=True, text=True, timeout=30)

    def test_start_marker_and_no_action(self):
        r = self.run_runner(GOOD + b"\0" * 100)
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("ZEEOS_INSTALL_START case=erase", r.stdout)
        self.assertIn("dry run:", r.stdout)
        self.assertNotIn("ZEEOS_INSTALL_DONE", r.stdout)

    def test_console_in_plan(self):
        r = self.run_runner(GOOD + b"console=tty0 ttyS0,115200\n")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("console=tty0 ttyS0,115200;", r.stdout)

    def test_phase6_preset_in_plan(self):
        r = self.run_runner(PHASE6 + b"\0" * 100)
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("ZEEOS_INSTALL_START case=erase", r.stdout)
        self.assertIn("console=tty0 ttyS0,115200;", r.stdout)
        self.assertIn("dry run: test preset branding_check=1 firstrun_check=1 layout=hybrid theme=dark "
                      "accent=#3584e4", r.stdout)
        self.assertNotIn("pw1", r.stdout)

    def test_no_phase6_line_without_keys(self):
        r = self.run_runner(GOOD)
        self.assertNotIn("test preset", r.stdout)

    def test_bad_phase6_value_fails_with_marker(self):
        r = self.run_runner(PHASE6.replace(b"=dark", b"=black"))
        self.assertEqual(r.returncode, 1)
        self.assertIn("ZEEOS_INSTALL_FAIL preset: firstrun_theme 'black'", r.stdout)

    def test_missing_preflight_reported(self):
        if (ai.MODULES / "zee-preflight" / "module.desc").is_file():
            self.skipTest("zee-preflight installed on this host")
        r = self.run_runner(GOOD)
        self.assertIn("zee-preflight is not installed", r.stdout)

    def test_bad_preset_fails_with_marker(self):
        r = self.run_runner(b"case=wipe\nuser=zee\npassword=x\n")
        self.assertEqual(r.returncode, 1)
        self.assertIn("ZEEOS_INSTALL_FAIL preset:", r.stdout)


class Markers(unittest.TestCase):
    def run_markers(self, root):
        env = dict(os.environ, DRY_RUN="1", ROOT=str(root))
        return subprocess.run(["bash", str(MARKERS)], env=env, capture_output=True, text=True,
                              timeout=30).stdout

    def fixture(self, d, windows):
        root = Path(d)
        (root / "boot/loader/entries").mkdir(parents=True)
        (root / "boot/loader/entries/x.conf").write_text("title ZeeOS (6.17.0) 44\n")
        cfg = "menuentry 'Windows Boot Manager (on /dev/vda1)' {\n}\n" if windows else ""
        (root / "boot/grub2").mkdir(parents=True)
        (root / "boot/grub2/grub.cfg").write_text(cfg)
        (root / "etc/default").mkdir(parents=True)
        (root / "etc/default/grub").write_text('GRUB_TIMEOUT=5\nGRUB_DEFAULT="ZeeOS"\n')
        return root

    def test_bootmenu_alongside(self):
        with tempfile.TemporaryDirectory() as d:
            out = self.run_markers(self.fixture(d, True))
        self.assertIn("ZEEOS_BOOTMENU zeeos=1 windows=1 default=ZeeOS timeout=5", out)
        self.assertRegex(out, r"ZEEOS_ROOTFS fstype=\S+ luks=")

    def test_bootmenu_erase(self):
        with tempfile.TemporaryDirectory() as d:
            out = self.run_markers(self.fixture(d, False))
        self.assertIn("ZEEOS_BOOTMENU zeeos=1 windows=0", out)

    def test_empty_root(self):
        with tempfile.TemporaryDirectory() as d:
            out = self.run_markers(d)
        self.assertIn("ZEEOS_BOOTMENU zeeos=0 windows=0 default=0 timeout=unset", out)


if __name__ == "__main__":
    unittest.main()
