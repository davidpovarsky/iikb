#!/usr/bin/env python3
"""Paired production-engine development measurement; never opens confirmation sets."""
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess

BASE = "773acd47778b6160740a40f121fb604ee56dd57c"
ROOT = Path(__file__).resolve().parents[3]
OUT = ROOT / "build/niv-context-development"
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
    print("SOURCE", head, "BASELINE", BASE, flush=True)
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
    manifest = {"baseline": BASE, "candidate": head, "fixtures": fixture_hashes,
                "learning": sha(HERE / "learning-development.json"),
                "sample_sha256": sha(samples), "purpose": "development only; no held-out data",
                "resource_sha256": {p.name: sha(p) for p in RESOURCES.iterdir() if p.is_file() and
                    p.name in ["he-modern.klm","he-sacred.klm","he-modern-kenlm.contexts","he-sacred-kenlm.contexts",
                    "he-symspell.nss","he-mixed-expanded.lexicon","he-modern-expanded.lexicon","he-sacred-expanded.lexicon",
                    "he-dicta-valid.words","he-network-v3.network","he-context-v3.contexts","he-context-expanded.contexts","he.contexts","he-context.txt"]}}
    (OUT / "results/manifest.json").write_text(json.dumps(manifest, indent=2))
    for side in ["baseline", "candidate"]:
        pkg = OUT / side
        (pkg / "Sources/KeyboardCore").mkdir(parents=True)
        for path in run(["git", "ls-tree", "-r", "--name-only", BASE, "--", CORE]).stdout.splitlines():
            dest = pkg / "Sources/KeyboardCore" / Path(path).relative_to(CORE)
            dest.parent.mkdir(parents=True, exist_ok=True)
            if side == "baseline":
                dest.write_bytes(subprocess.run(["git","show",BASE + ":" + path], cwd=ROOT, capture_output=True, check=True).stdout)
            else:
                shutil.copy2(ROOT / path, dest)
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
        (pkg / "Package.swift").write_text(PACKAGE)
        command = ["swift", "test", "-c", "release", "-Xswiftc", "-enable-testing", "--jobs", "2"]
        if side == "baseline":
            command += ["--filter", "HebrewSingleObservationNextTests"]
        tested = run(command, cwd=pkg, log=side + ".tests.log", allowed=side == "baseline")
        if side == "baseline":
            combined = tested.stdout + tested.stderr
            if tested.returncode == 0 or "nextWordLearnsOneActualObservationWithoutExplicitKeep" not in combined or "error:" in combined:
                raise RuntimeError("The baseline must fail the new behavioral test, not compilation.")
        print(side, "test_exit", tested.returncode, flush=True)
        run(["swift", "build", "-c", "release", "-Xswiftc", "-enable-testing", "--jobs", "2", "--product", "ContextDevelopment"],
            cwd=pkg, log=side + ".build.log")
        binary = Path(run(["swift","build","-c","release","--show-bin-path"], cwd=pkg).stdout.strip()) / "ContextDevelopment"
        measured = run([str(binary), str(RESOURCES), str(samples)], cwd=pkg, log=side + ".development.log")
        rows = json.loads(measured.stdout)
        (OUT / "results" / (side + ".json")).write_text(json.dumps(rows, ensure_ascii=False, indent=2))
        print(side, json.dumps([{k:v for k,v in row.items() if k != "diagnostics"} for row in rows], ensure_ascii=False), flush=True)
    format_files = [
        "Packages/KeyboardModules/Sources/KeyboardCore/Correction/HebrewPrediction.swift",
        "Packages/KeyboardModules/Sources/KeyboardCore/Correction/HebrewUnifiedFusion.swift",
        "Packages/KeyboardModules/Tests/KeyboardCoreTests/HebrewSingleObservationNextTests.swift",
        "scripts/hanlin-hebrew/context-development/main.swift",
    ]
    for name in format_files:
        run(["swift","format","format","--in-place",name])
    delta = subprocess.run(["git","diff","--",*format_files], cwd=ROOT, capture_output=True, check=True).stdout
    (OUT / "results/format.patch").write_bytes(delta)
    print("FORMATTING_DELTA_BYTES",len(delta),flush=True)

if __name__ == "__main__":
    main()
