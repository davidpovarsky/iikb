#!/usr/bin/env python3
"""Focused local helper contract checks; these are not keyboard/product tests."""
import base64
import hashlib
import json
import pathlib
import plistlib
import subprocess
import sys
import tempfile
import unittest

SCRIPT = pathlib.Path(__file__).with_name("prepare_xctestrun.py")


class PrepareTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = pathlib.Path(self.temp.name)
        self.fixture = b'{"schema":"niv-installed-ab-fixture/1","fixtureID":"local-helper-fixture"}\n'
        (self.root / "fixture.json").write_bytes(self.fixture)
        self.preflight = {"schema": "niv-installed-ab-preflight/1", "status": "verified",
                          "fixtureID": "local-helper-fixture", "fixtureSHA256": hashlib.sha256(self.fixture).hexdigest(),
                          "runID": "local-helper-only-not-an-installed-run", "keyboard": "niv", "phase": "cold"}
        self.document = {"QAHarnessUITests": {"TestBundlePath": "__TESTROOT__/Test.xctest",
                                              "EnvironmentVariables": {"EXISTING_SETTING": "keep"},
                                              "ExecutionTimeAllowance": 42}}

    def run_helper(self, output="bound.xctestrun"):
        (self.root / "preflight.json").write_text(json.dumps(self.preflight))
        (self.root / "base.xctestrun").write_bytes(plistlib.dumps(self.document))
        return subprocess.run([sys.executable, str(SCRIPT), "--fixture", str(self.root / "fixture.json"),
                               "--preflight", str(self.root / "preflight.json"), "--xctestrun", str(self.root / "base.xctestrun"),
                               "--output", str(self.root / output)], text=True, capture_output=True)

    def test_exact_input_bytes_preserved_without_other_settings_change(self):
        result = self.run_helper()
        self.assertEqual(result.returncode, 0, result.stderr)
        target = plistlib.loads((self.root / "bound.xctestrun").read_bytes())["QAHarnessUITests"]
        self.assertEqual(base64.b64decode(target["EnvironmentVariables"]["NIV_AB_FIXTURE_BASE64"]), self.fixture)
        self.assertEqual(base64.b64decode(target["EnvironmentVariables"]["NIV_AB_PREFLIGHT_BASE64"]), (self.root / "preflight.json").read_bytes())
        self.assertEqual(target["EnvironmentVariables"]["EXISTING_SETTING"], "keep")
        self.assertEqual(target["ExecutionTimeAllowance"], 42)
        self.assertEqual(target["TestBundlePath"], "__TESTROOT__/Test.xctest")
        self.assertNotIn("NIV_AB_FIXTURE_BASE64", result.stdout)

    def test_modern_configuration_selects_exact_ui_target(self):
        self.document = {"TestConfigurations": [{"TestTargets": [
            {"BlueprintName": "QAHarnessUITests", "EnvironmentVariables": {"KEEP": "value"}},
            {"BlueprintName": "OtherTests", "EnvironmentVariables": {"OTHER": "untouched"}}]}]}
        self.assertEqual(self.run_helper().returncode, 0)
        targets = plistlib.loads((self.root / "bound.xctestrun").read_bytes())["TestConfigurations"][0]["TestTargets"]
        self.assertIn("NIV_AB_FIXTURE_BASE64", targets[0]["EnvironmentVariables"])
        self.assertEqual(targets[1], self.document["TestConfigurations"][0]["TestTargets"][1])

    def test_hash_mismatch_rejected(self):
        self.preflight["fixtureSHA256"] = "0" * 64
        self.assertNotEqual(self.run_helper().returncode, 0)
        self.assertFalse((self.root / "bound.xctestrun").exists())

    def test_unverified_preflight_rejected(self):
        self.preflight["status"] = "unverified"
        self.assertNotEqual(self.run_helper().returncode, 0)

    def test_output_overwrite_rejected(self):
        (self.root / "bound.xctestrun").write_bytes(b"original")
        self.assertNotEqual(self.run_helper().returncode, 0)
        self.assertEqual((self.root / "bound.xctestrun").read_bytes(), b"original")

    def test_changed_testroot_rejected(self):
        (self.root / "elsewhere").mkdir()
        self.assertNotEqual(self.run_helper("elsewhere/bound.xctestrun").returncode, 0)

    def test_ambiguous_configuration_rejected(self):
        self.document = {"TestConfigurations": [{"TestTargets": [{"BlueprintName": "QAHarnessUITests"}]}] * 2}
        self.assertNotEqual(self.run_helper().returncode, 0)


if __name__ == "__main__":
    unittest.main()
