#!/usr/bin/env python3
"""Bind frozen inputs to a copy of an existing build-for-testing xctestrun.

This does not build, boot, install, launch, reset, contact a host, or run a test.
Its output must be used by the Native owner on the already prepared foreground host.
"""
import argparse
import base64
import copy
import hashlib
import json
import plistlib
from pathlib import Path


def fail(message):
    raise SystemExit(message)


def bounded(path):
    data = path.read_bytes()
    if not data or len(data) > 1_048_576:
        fail("input absent or larger than 1 MiB: " + path.name)
    return data


def target_nodes(document, name):
    if "TestConfigurations" in document:
        return [target for configuration in document["TestConfigurations"]
                for target in configuration.get("TestTargets", [])
                if target.get("BlueprintName") == name]
    return [value for key, value in document.items()
            if key == name and isinstance(value, dict)]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--fixture", type=Path, required=True)
    parser.add_argument("--preflight", type=Path, required=True)
    parser.add_argument("--xctestrun", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--target", default="QAHarnessUITests")
    args = parser.parse_args()
    fixture_bytes = bounded(args.fixture)
    preflight_bytes = bounded(args.preflight)
    fixture, preflight = json.loads(fixture_bytes), json.loads(preflight_bytes)
    if fixture.get("schema") != "niv-installed-ab-fixture/1":
        fail("wrong fixture schema")
    if preflight.get("schema") != "niv-installed-ab-preflight/1" or preflight.get("status") != "verified":
        fail("preflight is not a verified installed observation")
    fixture_hash = hashlib.sha256(fixture_bytes).hexdigest()
    if preflight.get("fixtureSHA256") != fixture_hash or preflight.get("fixtureID") != fixture.get("fixtureID"):
        fail("preflight does not bind the exact fixture bytes")
    if preflight.get("keyboard") not in {"apple", "niv"} or preflight.get("phase") not in {"cold", "warm"}:
        fail("unknown variant or phase")
    if args.output.exists() or args.output.resolve() == args.xctestrun.resolve():
        fail("refusing to overwrite an existing xctestrun")
    # __TESTROOT__ paths remain valid only beside the original built test products.
    if args.output.parent.resolve() != args.xctestrun.parent.resolve():
        fail("output must stay beside the original xctestrun to preserve __TESTROOT__")
    document = plistlib.loads(bounded(args.xctestrun))
    targets = target_nodes(document, args.target)
    if len(targets) != 1:
        fail("expected exactly one matching UI-test target/configuration")
    target = targets[0]
    environment = copy.deepcopy(target.get("EnvironmentVariables", {}))
    environment["NIV_AB_FIXTURE_BASE64"] = base64.b64encode(fixture_bytes).decode("ascii")
    environment["NIV_AB_PREFLIGHT_BASE64"] = base64.b64encode(preflight_bytes).decode("ascii")
    target["EnvironmentVariables"] = environment
    args.output.write_bytes(plistlib.dumps(document, fmt=plistlib.FMT_XML, sort_keys=True))
    args.output.chmod(0o600)
    # Metadata only: do not expose confirmation text or input base64 to the engine editor.
    print(json.dumps({"status": "prepared_not_run", "runID": preflight["runID"],
                      "fixtureID": fixture["fixtureID"], "fixtureSHA256": fixture_hash,
                      "output": str(args.output), "keyboard": preflight["keyboard"],
                      "phase": preflight["phase"], "testIdentifier": args.target + "/NivContinuousComparison/" +
                      ("testNivContinuous" if preflight["keyboard"] == "niv" else "testAppleContinuous")}, sort_keys=True))


if __name__ == "__main__":
    main()
