# SPDX-License-Identifier: GPL-3.0-or-later
"""zee-autopreset: the hardening drop-in (#321), the branding drop-in and the first-run wizard preset (#338) land only
in the target root, the Phase 6 ones only when the preset asks for them, and a dry run writes nothing."""

import importlib.util
import json
import sys
import tempfile
import types
import unittest
from pathlib import Path
from unittest import mock

HERE = Path(__file__).resolve().parent


class GS:
    def __init__(self, values):
        self.values = dict(values)

    def value(self, k):
        return self.values.get(k)

    def insert(self, k, v):
        self.values[k] = v


def load(gs):
    fake = types.ModuleType("libcalamares")
    fake.globalstorage = gs
    fake.utils = types.SimpleNamespace(debug=lambda *_: None)
    sys.modules["libcalamares"] = fake
    spec = importlib.util.spec_from_file_location("zee_autopreset", HERE.parent / "main.py")
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


class AutopresetTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        t = Path(self.tmp.name)
        self.root, self.run_dir, self.fb = t / "target", t / "run", t / "firstboot"
        for d in (self.root / "usr/lib/systemd/system", self.root / "usr/libexec", self.root / "etc",
                  self.run_dir, self.fb):
            d.mkdir(parents=True)
        (self.run_dir / "preset.json").write_text(json.dumps({"user": "zee", "password": "x"}))
        (self.fb / "zeeos-install-markers.service").write_text("[Unit]\n")
        (self.fb / "zeeos-install-markers").write_text("#!/bin/sh\n")

    def tearDown(self):
        self.tmp.cleanup()

    def set_preset(self, **extra):
        (self.run_dir / "preset.json").write_text(json.dumps({"user": "zee", "password": "s3cret-pw",
                                                              "luks_passphrase": "s3cret-lp", **extra}))

    def assert_relabelled_in_root(self, mod, calls, rel):
        path = self.root / rel
        setfiles = [c for c in calls if c[0] == "setfiles" and str(path) in c]
        self.assertEqual(len(setfiles), 1, rel)
        self.assertIn(str(path.parent), setfiles[0])
        for c in calls:
            if c[0] == "setfiles":
                self.assertEqual(c[1:5], ["-F", "-r", str(self.root), mod.FILE_CONTEXTS])
                for p in c[5:]:
                    self.assertTrue(Path(p).resolve().is_relative_to(self.root.resolve()), p)

    def run_job(self, dry):
        mod = load(GS({"rootMountPoint": str(self.root), "zeeDryRun": dry}))
        mod.RUN, mod.FIRSTBOOT = self.run_dir, self.fb
        calls = []
        ok = types.SimpleNamespace(returncode=0, stdout="", stderr="")
        with mock.patch.object(mod.subprocess, "run", side_effect=lambda a, **_: calls.append(a) or ok):
            self.assertIsNone(mod.run())
        return mod, calls

    def test_dropin_written_and_relabelled(self):
        mod, calls = self.run_job(dry=False)
        dropin = self.root / mod.HARDENING_DROPIN
        self.assertEqual(dropin.read_text().splitlines()[1:], ["[Unit]", "ConditionKernelCommandLine="])
        self.assertEqual(dropin.stat().st_mode & 0o777, 0o644)
        setfiles = [c for c in calls if c[0] == "setfiles" and str(dropin) in c]
        self.assertEqual(len(setfiles), 1)
        self.assertIn(str(dropin.parent), setfiles[0])
        # every path handed to setfiles is inside the target root
        for c in calls:
            if c[0] == "setfiles":
                self.assertEqual(c[1:5], ["-F", "-r", str(self.root), mod.FILE_CONTEXTS])
                for p in c[5:]:
                    self.assertTrue(Path(p).resolve().is_relative_to(self.root.resolve()), p)

    def test_dry_run_writes_nothing(self):
        mod, calls = self.run_job(dry=True)
        self.assertEqual(calls, [])
        self.assertFalse((self.root / mod.HARDENING_DROPIN).exists())
        self.assertFalse((self.root / "etc/hostname").exists())

    def test_no_phase6_keys_no_branding_or_firstrun(self):
        """Presets without branding_check/firstrun_check (every install-test case without PHASE6_PRESET=1) must not
        make the installed system announce checks the harness would then fail."""
        self.set_preset()
        mod, calls = self.run_job(dry=False)
        self.assertTrue((self.root / mod.HARDENING_DROPIN).is_file())
        self.assertFalse((self.root / mod.BRANDING_DROPIN).exists())
        self.assertFalse((self.root / mod.BRANDING_DROPIN).parent.exists())
        self.assertFalse((self.root / mod.FIRSTRUN_PRESET).exists())
        self.assertFalse(any(str(self.root / mod.BRANDING_DROPIN) in c for c in calls))

    def test_branding_dropin_written_and_relabelled(self):
        self.set_preset(branding_check="1")
        mod, calls = self.run_job(dry=False)
        dropin = self.root / mod.BRANDING_DROPIN
        self.assertEqual(mod.BRANDING_DROPIN,
                         "etc/systemd/system/zeeos-branding-check.service.d/50-zeeos-test-preset.conf")
        self.assertEqual(dropin.read_text().splitlines()[1:], ["[Unit]", "ConditionKernelCommandLine="])
        self.assertEqual(dropin.stat().st_mode & 0o777, 0o644)
        self.assert_relabelled_in_root(mod, calls, mod.BRANDING_DROPIN)
        self.assert_relabelled_in_root(mod, calls, mod.HARDENING_DROPIN)
        self.assertFalse((self.root / mod.FIRSTRUN_PRESET).exists())

    def test_firstrun_preset_written_and_relabelled(self):
        self.set_preset(firstrun_check="1", firstrun_layout="mac", firstrun_theme="auto", firstrun_accent="#00ff7a")
        mod, calls = self.run_job(dry=False)
        f = self.root / mod.FIRSTRUN_PRESET
        text = f.read_text()
        self.assertEqual([l for l in text.splitlines() if not l.startswith("#")],
                         ["layout=mac", "theme=auto", "accent=#00ff7a"])
        self.assertEqual(f.stat().st_mode & 0o777, 0o644)
        # only the wizard preset: no password, passphrase or user name
        for secret in ("s3cret-pw", "s3cret-lp", "password", "zee\n"):
            self.assertNotIn(secret, text)
        self.assert_relabelled_in_root(mod, calls, mod.FIRSTRUN_PRESET)
        self.assertFalse((self.root / mod.BRANDING_DROPIN).exists())

    def test_dry_run_with_phase6_keys_writes_nothing(self):
        self.set_preset(branding_check="1", firstrun_check="1", firstrun_layout="hybrid", firstrun_theme="dark",
                        firstrun_accent="#3584e4")
        mod, calls = self.run_job(dry=True)
        self.assertEqual(calls, [])
        for rel in (mod.HARDENING_DROPIN, mod.BRANDING_DROPIN, mod.FIRSTRUN_PRESET, "etc/hostname"):
            self.assertFalse((self.root / rel).exists(), rel)
        self.assertFalse((self.root / "etc/zeeos").exists())


if __name__ == "__main__":
    unittest.main()
