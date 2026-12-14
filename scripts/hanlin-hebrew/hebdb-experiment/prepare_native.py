#!/usr/bin/env python3
"""Stage the unmodified product core and this frozen benchmark in a private Swift package."""
import argparse
import hashlib
import json
from pathlib import Path
import shutil
import subprocess

TESTS = [
    "HebrewUnifiedFusionTests.swift", "HanlinWeightedHebrewTests.swift",
    "HebrewSingleObservationNextTests.swift", "HebrewScopedKeepCompatibilityTests.swift",
    "HebrewDomainTests.swift", "HanlinVendorLexiconTests.swift", "TestDocument.swift",
    "HebrewMemoryQuoteCompatibilityTests.swift", "NewlinePredictionContextTests.swift",
    "NivCloudPredictionTests.swift", "NivCloudOwnedContextTests.swift",
]
PACKAGE = """// swift-tools-version: 6.2
import PackageDescription
let package = Package(name: "NivContextDevelopment", platforms: [.macOS(.v26)], targets: [
    .target(name: "KeyboardCore", exclude: ["AGENTS.md"]),
    .target(name: "NivKenLM", path: "Vendor/NivKenLM",
        exclude: ["LICENSE", "COPYING", "COPYING.3", "COPYING.LESSER.3", "LICENSE-double-conversion", "UPSTREAM.json", "src/util/usage.cc"],
        sources: ["NivKenLM.cpp", "src"], publicHeadersPath: "include",
        cxxSettings: [.define("KENLM_MAX_ORDER", to: "6"), .define("_LIBCPP_ENABLE_CXX17_REMOVED_UNARY_BINARY_FUNCTION"), .headerSearchPath("src")]),
    .target(name: "NivSymSpellSwift", path: "Vendor/NivSymSpellSwift", exclude: ["LICENSE", "UPSTREAM.json"],
        swiftSettings: [.swiftLanguageMode(.v5)]),
    .target(name: "NivNativeAdapter", dependencies: ["KeyboardCore", "NivKenLM", "NivSymSpellSwift"],
        swiftSettings: [.defaultIsolation(MainActor.self)]),
    .executableTarget(name: "ContextDevelopment", dependencies: ["KeyboardCore", "NivNativeAdapter"]),
    .testTarget(name: "KeyboardCoreTests", dependencies: ["KeyboardCore"], sources: TEST_SOURCES)
], cxxLanguageStandard: .cxx17)
"""
def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--repository", type=Path, required=True)
    ap.add_argument("--out", type=Path, required=True)
    args = ap.parse_args()
    root = args.repository.resolve()
    out = args.out.resolve()
    out.mkdir(parents=True, exist_ok=False)
    module = "Packages/KeyboardModules/"
    manifest = {"schema":"niv-hebdb-native-source/1",
                "source_commit":subprocess.check_output(["git","rev-parse","HEAD"],cwd=root,text=True).strip(),
                "files":{}}
    def copy(source, target):
        dest = out / target
        dest.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(root/source, dest)
    for source in subprocess.check_output(["git","ls-files",module+"Sources/KeyboardCore",module+"Vendor/NivKenLM",module+"Vendor/NivSymSpellSwift"],cwd=root,text=True).splitlines():
        relative = source.removeprefix(module)
        copy(source,relative)
    copy(module+"Sources/KeyboardStore/NativeHebrewEngines.swift","Sources/NivNativeAdapter/NativeHebrewEngines.swift")
    copy("scripts/hanlin-hebrew/hebdb-experiment/benchmark.swift","Sources/ContextDevelopment/main.swift")
    for test in TESTS:
        copy(module+"Tests/KeyboardCoreTests/"+test,"Tests/KeyboardCoreTests/"+test)
    (out/"Package.swift").write_text(PACKAGE.replace("TEST_SOURCES",json.dumps(TESTS)))
    for p in sorted(out.rglob("*")):
        if p.is_file():
            manifest["files"][str(p.relative_to(out))]={"bytes":p.stat().st_size,"sha256":hashlib.sha256(p.read_bytes()).hexdigest()}
    (out/"source-manifest.json").write_text(json.dumps(manifest,indent=2)+"\n")
    print(json.dumps({"source_commit":manifest["source_commit"],"files":len(manifest["files"]),"bytes":sum(i["bytes"] for i in manifest["files"].values())}))
if __name__=="__main__":
    main()
