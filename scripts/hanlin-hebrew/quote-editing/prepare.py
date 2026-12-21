#!/usr/bin/env python3
import argparse
import datetime
import hashlib
import json
import pathlib
import shutil
import subprocess

p = argparse.ArgumentParser()
p.add_argument("repository", type=pathlib.Path)
p.add_argument("output", type=pathlib.Path)
args = p.parse_args()
repo, out = args.repository.resolve(), args.output.resolve()
assert not out.exists(), out
out.mkdir(parents=True)
source = repo / "Packages/KeyboardModules/Sources/KeyboardCore"
for path in source.rglob("*.swift"):
    target = out / "Sources/KeyboardCore" / path.relative_to(source)
    target.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(path, target)
tests = repo / "Packages/KeyboardModules/Tests/KeyboardCoreTests"
target = out / "Tests/KeyboardCoreTests"
target.mkdir(parents=True)
names = [
    "TestDocument.swift", "NetworkTests.swift", "HebrewDomainTests.swift",
    "HanlinWeightedHebrewTests.swift", "NivCloudPredictionTests.swift",
    "NivCloudOwnedContextTests.swift", "NewlinePredictionContextTests.swift",
    "HebrewMemoryQuoteCompatibilityTests.swift", "HebrewQuoteBoundaryTests.swift",
    "HebrewUnifiedFusionTests.swift", "OnceTypedPredictionTests.swift",
    "HanlinVendorLexiconTests.swift", "EditingTests.swift", "HebrewQuoteEditingTests.swift",
]
for name in names:
    shutil.copy2(tests / name, target / name)
original = (tests / "TypingModelTests.swift").read_text()
fixture = original[:original.index("private let grid")]
(target / "SharedTestLexicon.swift").write_text(fixture)
(out / "Package.swift").write_text("""// swift-tools-version: 6.2
import PackageDescription
let package = Package(
    name: "NivHebrewQuoteEditing",
    platforms: [.macOS(.v26)],
    targets: [
        .target(name: "KeyboardCore"),
        .testTarget(name: "KeyboardCoreTests", dependencies: ["KeyboardCore"])
    ]
)
""")
manifest = {
    "schema": "niv-hebrew-quote-editing-source/1",
    "utc": datetime.datetime.now(datetime.timezone.utc).isoformat(),
    "source_commit": subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=repo, text=True).strip(),
    "product_base": "71e3dd7d7fd5175df300be2384c3212392ad4d50",
    "shared_fixture_source": "TypingModelTests.swift, original prefix before private let grid",
    "files": {},
}
for path in sorted(out.rglob("*")):
    if path.is_file():
        data = path.read_bytes()
        manifest["files"][str(path.relative_to(out))] = {"bytes": len(data), "sha256": hashlib.sha256(data).hexdigest()}
(out / "source-manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")
print(json.dumps({"source": manifest["source_commit"], "files": len(manifest["files"])}))
