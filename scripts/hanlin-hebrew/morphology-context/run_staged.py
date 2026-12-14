#!/usr/bin/env python3
"""Run the frozen morphology v1 package on the two existing development inputs only."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import subprocess
import time

p = argparse.ArgumentParser(description=__doc__)
p.add_argument("--workspace", required=True, type=Path)
p.add_argument("--revision", required=True)
p.add_argument("--attempt", default=1, type=int)
a = p.parse_args()
root = a.workspace
package = root / "build/morphology-language"
evidence = root / "evidence/morphology-v1"
out = evidence / ("attempt-" + str(a.attempt))
out.mkdir(exist_ok=False)
environment = dict(os.environ, DEVELOPER_DIR="/Applications/Xcode_27.2.app/Contents/Developer")
environment["PATH"] = "/opt/homebrew/bin:" + environment["PATH"]
source = json.loads((evidence / "source-manifest.json").read_text())
for name, expected in source["files"].items():
    assert hashlib.sha256((package / name).read_bytes()).hexdigest() == expected, name
manifest = {"revision": a.revision, "source_manifest_sha256": hashlib.sha256(
    (evidence / "source-manifest.json").read_bytes()).hexdigest(), "commands": [],
    "scope": "Existing development inputs only. No independent confirmation or private data."}


def save():
    (out / "execution.json").write_text(json.dumps(manifest, indent=2) + "\n")


def run(command, label, timeout):
    before = time.monotonic()
    with (out / (label + ".stdout.log")).open("w") as stdout, (out / (label + ".stderr.log")).open("w") as stderr:
        result = subprocess.run(["/usr/bin/time", "-lp"] + command, cwd=package, env=environment,
                                stdout=stdout, stderr=stderr, timeout=timeout)
    record = {"label": label, "command": command, "returncode": result.returncode,
              "wall_seconds": time.monotonic() - before}
    manifest["commands"].append(record)
    save()
    print(json.dumps(record), flush=True)
    if result.returncode:
        print((out / (label + ".stdout.log")).read_text()[-9000:])
        print((out / (label + ".stderr.log")).read_text()[-9000:])
        raise SystemExit(result.returncode)


save()
selected = ("HebrewUnifiedFusionTests|HanlinWeightedHebrewTests|HebrewSingleObservationNextTests|"
            "HebrewScopedKeepCompatibilityTests|HebrewDomainTests|HebrewMemoryQuoteCompatibilityTests|"
            "HebrewMorphologyContextTests")
run(["xcrun", "swift", "test", "-c", "release", "-Xswiftc", "-enable-testing",
     "--jobs", "1", "--filter", selected], "tests", 420)
run(["xcrun", "swift", "build", "-c", "release", "-Xswiftc", "-enable-testing",
     "--jobs", "1", "--product", "ContextDevelopment"], "build", 420)
binary = package / ".build/release/ContextDevelopment"
baseline = root / "evidence/baseline.ContextDevelopment"
assert hashlib.sha256(baseline.read_bytes()).hexdigest() == "495c655311be6e2c8b0772d4ef8fbb9fc6d27f4a664e8918d28ad04c224581ab"
manifest["binary_sha256"] = hashlib.sha256(binary.read_bytes()).hexdigest()
manifest["baseline_binary_sha256"] = hashlib.sha256(baseline.read_bytes()).hexdigest()
inputs = {
    "development": ("development.json", "39ce960861c09b7f663f63e956c1faa13c2a747e457ddf008ba665c136ac65d9"),
    "public-development500": ("public-modern-development-500.json", "9cbf9e7f70b8be1bdf1f19d215d2adc1ca8efb8e08b3d84520420a67fbef558f"),
}
resources = root / "Packages/KeyboardModules/Sources/KeyboardStore/Resources/Languages"
summary = {}
for label, (name, expected) in inputs.items():
    sample = root / "evidence" / name
    assert hashlib.sha256(sample.read_bytes()).hexdigest() == expected
    for engine, executable in [("baseline", baseline), ("candidate", binary)]:
        arguments = [str(executable), str(resources), str(sample)]
        if engine == "candidate": arguments.append(str(package / "MorphologyData"))
        key = label + "-" + engine
        run(arguments, key, 150)
        rows = json.loads((out / (key + ".stdout.log")).read_text())
        summary[key] = [{k: v for k, v in row.items() if k not in ["diagnostics", "interleaving_witness"]} for row in rows]
manifest["summary"] = summary
save()
print(json.dumps({"binary_sha256": manifest["binary_sha256"], "summary": summary}), flush=True)
print((out / "tests.stdout.log").read_text()[-4500:])
print((out / "tests.stderr.log").read_text()[-4500:])
