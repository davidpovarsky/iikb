#!/usr/bin/env python3
"""Paired production-engine development measurement; never opens confirmation sets."""
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys

POOL = "--pool" in sys.argv
DOMAIN = "--domain" in sys.argv
if POOL and DOMAIN:
    raise ValueError("Choose one isolated collection experiment.")
BASE = ("ade55111daf27b87b6f8077e46b8271e48142be1" if DOMAIN else
        "eaa635a1db44e63e44f2b6e88b19accd51c8251f" if POOL else
        "773acd47778b6160740a40f121fb604ee56dd57c")
ROOT = Path(__file__).resolve().parents[3]
OUT = ROOT / ("build/niv-context-development-domain" if DOMAIN else
              "build/niv-context-development-pool" if POOL else "build/niv-context-development")
CORE = "Packages/KeyboardModules/Sources/KeyboardCore"
RESOURCES = ROOT / "Packages/KeyboardModules/Sources/KeyboardStore/Resources/Languages"
HERE = Path(__file__).resolve().parent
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
    .testTarget(name: "KeyboardCoreTests", dependencies: ["KeyboardCore"])
], cxxLanguageStandard: .cxx17)
"""

FOCUSED_TESTS = [
    "HebrewUnifiedFusionTests.swift", "HanlinWeightedHebrewTests.swift",
    "HebrewSingleObservationNextTests.swift", "HebrewScopedKeepCompatibilityTests.swift",
    "HebrewDomainTests.swift", "HanlinVendorLexiconTests.swift", "TestDocument.swift",
]
if DOMAIN:
    FOCUSED_TESTS.append("HebrewDomainCandidateBudgetTests.swift")

def package_for_mode(focused=False):
    if not focused:
        return PACKAGE
    return PACKAGE.replace(
        '.testTarget(name: "KeyboardCoreTests", dependencies: ["KeyboardCore"])',
        '.testTarget(name: "KeyboardCoreTests", dependencies: ["KeyboardCore"], sources: '
        + json.dumps(FOCUSED_TESTS) + ')')

def run(command, cwd=ROOT, log=None, allowed=False):
    (OUT / "results/current-phase.json").write_text(json.dumps({"command": command, "cwd": str(cwd), "log": log}))
    print("COMMAND", " ".join(command), flush=True)
    if log:
        path = OUT / "results" / log
        with path.open("w") as output:
            completed = subprocess.run(command, cwd=cwd, stdout=output, stderr=subprocess.STDOUT, text=True, timeout=1200)
        result = subprocess.CompletedProcess(command, completed.returncode, path.read_text(), "")
    else:
        result = subprocess.run(command, cwd=cwd, capture_output=True, text=True, timeout=1200)
    if result.returncode and not allowed:
        print((result.stdout + result.stderr)[-16000:], flush=True)
        raise RuntimeError("Command failed: " + " ".join(command))
    return result

def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

def compare_collection(paired, experiment):
    """Compare declared development rows without reading a held-out fixture."""
    assert experiment in ["pool", "domain"]
    by_key = lambda rows: {(row["domain"], row["mode"]): row for row in rows}
    old, new = by_key(paired["baseline"]), by_key(paired["candidate"])
    assert old.keys() == new.keys()
    changed_mode = lambda key: key[1] == "mixed" if experiment == "pool" else key[1] != "mixed"
    missing_metric = "kenlm_missing" if experiment == "pool" else "domain_missing"
    missing_before = sum(row[missing_metric] for key, row in old.items() if changed_mode(key))
    missing_after = sum(row[missing_metric] for key, row in new.items() if changed_mode(key))
    unchanged_modes = [key for key in old if not changed_mode(key) and old[key] != new[key]]
    regressions = []
    quality_metrics = ["cold3", "after_one3", "after_two3"]
    if experiment == "domain":
        quality_metrics += ["prefix_top2", "prefix_coverage"]
    for key in old:
        for metric in quality_metrics:
            if new[key][metric] < old[key][metric]:
                regressions.append({"row": key, "metric": metric,
                                    "baseline": old[key][metric], "candidate": new[key][metric]})
        for metric in ["automatic_changes", "prefix_weak_learning"]:
            if new[key][metric] > old[key][metric]:
                regressions.append({"row": key, "metric": metric,
                                    "baseline": old[key][metric], "candidate": new[key][metric]})
    witness = (any(row["interleaving_witness"] for row in new.values() if row["mode"] == "mixed")
               if experiment == "pool" else True)
    return {"experiment": experiment, "missing_before": missing_before, "missing_after": missing_after,
            "actual_both_domain_tail_witness": witness if experiment == "pool" else None,
            "unchanged_modes_changed": unchanged_modes, "regressions": regressions,
            "passed": missing_before > 0 and missing_after == 0 and witness
                      and not unchanged_modes and not regressions}

def main():
    if OUT.exists():
        raise RuntimeError("Preserve existing measurement; output must be new.")
    (OUT / "results").mkdir(parents=True)
    # Existing Core tests resolve resources and architecture source relative to #filePath.
    # Their symlinked package path resolves the repository root to ROOT/build.
    for name in run(["git", "ls-files"]).stdout.splitlines():
        source = ROOT / name
        destination = OUT.parent / name
        if source.is_file():
            destination.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(source, destination)
    head = run(["git", "rev-parse", "HEAD"]).stdout.strip()
    candidate = head if DOMAIN else ("0bb9ca11d1e8d76a051e5e7e03f905d7b814b8f7" if POOL else "eaa635a1db44e63e44f2b6e88b19accd51c8251f")
    print("SOURCE", candidate, "HARNESS", head, "BASELINE", BASE, flush=True)
    print(run(["swift", "--version"]).stdout, flush=True)
    inputs = []
    fixture_hashes = {}
    for name in ["modern", "mixed", "torah"]:
        path = ROOT / ("scripts/hanlin-hebrew/qa-quicktype-comparison/Continuous/fixtures/development/continuous-development-" + name + "-v1.json")
        data = json.loads(path.read_text())
        fixture_hashes[path.name] = sha(path)
        words = data["expectedText"].split()
        for index, target in enumerate(words):
            if not all("\u05d0" <= c <= "\u05ea" or c in "׳״" for c in target):
                continue
            inputs.append({"domain": "modern" if name != "torah" else "torah",
                           "context": " ".join(words[:index]) + (" " if index else ""), "target": target})
    learning = json.loads((HERE / "learning-development.json").read_text())
    inputs += learning
    samples = OUT / "development.json"
    samples.write_text(json.dumps(inputs, ensure_ascii=False))
    manifest = {"baseline": BASE, "candidate": candidate, "harness": head, "fixtures": fixture_hashes,
                "learning": sha(HERE / "learning-development.json"),
                "sample_sha256": sha(samples), "purpose": "development only; no held-out data",
                "resource_sha256": {p.name: sha(p) for p in RESOURCES.iterdir() if p.is_file() and
                    p.name in ["he-modern.klm","he-sacred.klm","he-modern-kenlm.contexts","he-sacred-kenlm.contexts",
                    "he-symspell.nss","he-mixed-expanded.lexicon","he-modern-expanded.lexicon","he-sacred-expanded.lexicon",
                    "he-dicta-valid.words","he-network-v3.network","he-context-v3.contexts","he-context-expanded.contexts","he.contexts","he-context.txt"]}}
    (OUT / "results/manifest.json").write_text(json.dumps(manifest, indent=2))
    paired = {}
    for side in ["baseline", "candidate"]:
        pkg = OUT / side
        (pkg / "Sources/KeyboardCore").mkdir(parents=True)
        for path in run(["git", "ls-tree", "-r", "--name-only", BASE, "--", CORE]).stdout.splitlines():
            dest = pkg / "Sources/KeyboardCore" / Path(path).relative_to(CORE)
            dest.parent.mkdir(parents=True, exist_ok=True)
            if side == "baseline":
                dest.write_bytes(subprocess.run(["git","show",BASE + ":" + path], cwd=ROOT, capture_output=True, check=True).stdout)
            else:
                dest.write_bytes(subprocess.run(["git", "show", candidate + ":" + path], cwd=ROOT, capture_output=True, check=True).stdout)
        (pkg / "Vendor").mkdir()
        for name in ["NivKenLM", "NivSymSpellSwift"]:
            (pkg / "Vendor" / name).symlink_to(ROOT / "Packages/KeyboardModules/Vendor" / name, target_is_directory=True)
        (pkg / "Sources/KeyboardEnglish").symlink_to(
            ROOT / "Packages/KeyboardModules/Sources/KeyboardEnglish", target_is_directory=True)
        (pkg / "Sources/NivNativeAdapter").mkdir()
        shutil.copy2(ROOT / "Packages/KeyboardModules/Sources/KeyboardStore/NativeHebrewEngines.swift",
                     pkg / "Sources/NivNativeAdapter/NativeHebrewEngines.swift")
        (pkg / "Sources/ContextDevelopment").mkdir()
        shutil.copy2(HERE / "main.swift", pkg / "Sources/ContextDevelopment/main.swift")
        (pkg / "Tests").mkdir()
        (pkg / "Tests/KeyboardCoreTests").symlink_to(ROOT / "Packages/KeyboardModules/Tests/KeyboardCoreTests", target_is_directory=True)
        (pkg / "Package.swift").write_text(package_for_mode(focused=True))
        command = ["swift", "test", "-c", "release", "-Xswiftc", "-enable-testing", "--jobs", "2"]
        if side == "baseline":
            command += ["--filter", "HebrewDomainCandidateBudgetTests" if DOMAIN else "HebrewSingleObservationNextTests"]
        if not POOL or side == "candidate":
            if side == "candidate":
                selection = "HebrewSingleObservationNextTests|HebrewScopedKeepCompatibilityTests"
                if POOL or DOMAIN:
                    selection += "|HebrewUnifiedFusionTests|HanlinWeightedHebrewTests|HebrewDomainTests"
                if DOMAIN:
                    selection += "|HebrewDomainCandidateBudgetTests"
                command += ["--filter", selection]
            tested = run(command, cwd=pkg, log=side + ".tests.log", allowed=side == "baseline")
            if side == "baseline":
                combined = tested.stdout + tested.stderr
                expected = "selectedDomainCandidatesAreNotCrowdedOutBeforeRanking" if DOMAIN else "nextWordLearnsOneActualObservationWithoutExplicitKeep"
                if tested.returncode == 0 or expected not in combined or "error:" in combined:
                    raise RuntimeError("The baseline must fail the new behavioral test, not compilation.")
            print(side, "test_exit", tested.returncode, flush=True)
        run(["swift", "build", "-c", "release", "-Xswiftc", "-enable-testing", "--jobs", "2", "--product", "ContextDevelopment"],
            cwd=pkg, log=side + ".build.log")
        binary = Path(run(["swift","build","-c","release","--show-bin-path"], cwd=pkg).stdout.strip()) / "ContextDevelopment"
        measured = run([str(binary), str(RESOURCES), str(samples)], cwd=pkg, log=side + ".development.log")
        rows = json.loads(measured.stdout)
        paired[side] = rows
        (OUT / "results" / (side + ".json")).write_text(json.dumps(rows, ensure_ascii=False, indent=2))
        print(side, json.dumps([{k:v for k,v in row.items() if k != "diagnostics"} for row in rows], ensure_ascii=False), flush=True)
    if POOL or DOMAIN:
        comparison = compare_collection(paired, "domain" if DOMAIN else "pool")
        (OUT / "results" / ("domain-comparison.json" if DOMAIN else "pool-comparison.json")).write_text(
            json.dumps(comparison, indent=2))
        if not comparison["passed"]:
            raise RuntimeError("Development collection contract failed; preserve evidence, do not promote.")
    format_files = [
        "Packages/KeyboardModules/Sources/KeyboardCore/Correction/HebrewPrediction.swift",
        "Packages/KeyboardModules/Sources/KeyboardCore/Correction/HebrewUnifiedFusion.swift",
        "Packages/KeyboardModules/Tests/KeyboardCoreTests/HebrewSingleObservationNextTests.swift",
        "Packages/KeyboardModules/Tests/KeyboardCoreTests/HebrewScopedKeepCompatibilityTests.swift",
        "Packages/KeyboardModules/Tests/KeyboardCoreTests/HebrewDomainCandidateBudgetTests.swift",
        "scripts/hanlin-hebrew/context-development/main.swift",
    ]
    for name in format_files:
        run(["swift","format","format","--in-place",name])
    delta = subprocess.run(["git","diff","--",*format_files], cwd=ROOT, capture_output=True, check=True).stdout
    (OUT / "results/format.patch").write_bytes(delta)
    print("FORMATTING_DELTA_BYTES",len(delta),flush=True)

if __name__ == "__main__":
    main()
