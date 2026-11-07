# SPDX-License-Identifier: GPL-3.0-or-later
"""zee-autopreset: the hardening drop-in (#321) lands only in the target root, and a dry run writes nothing."""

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


if __name__ == "__main__":
    unittest.main()
