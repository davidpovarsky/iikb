#!/usr/bin/env python3
"""Run the native cold-context development gate without opening held-out inputs."""
import argparse
import ast
import datetime
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import time

ROOT = Path(__file__).resolve().parents[3]
HERE = Path(__file__).resolve().parent
FOCUSED = [
    "HebrewUnifiedFusionTests.swift", "HanlinWeightedHebrewTests.swift",
    "HebrewSingleObservationNextTests.swift", "HebrewScopedKeepCompatibilityTests.swift",
    "HebrewDomainTests.swift", "HanlinVendorLexiconTests.swift", "TestDocument.swift",
    "HebrewMemoryQuoteCompatibilityTests.swift",
]
FILTER = "|".join([
    "HebrewUnifiedFusionTests", "HanlinWeightedHebrewTests",
    "HebrewSingleObservationNextTests", "HebrewScopedKeepCompatibilityTests",
    "HebrewDomainTests", "HebrewMemoryQuoteCompatibilityTests",
    "HebrewContextProbabilityTests",
])
PRODUCT = [
    "Packages/KeyboardModules/Sources/KeyboardCore/Correction/HebrewExtraEngines.swift",
    "Packages/KeyboardModules/Sources/KeyboardCore/Correction/HebrewPrediction.swift",
    "Packages/KeyboardModules/Sources/KeyboardCore/Correction/HebrewUnifiedFusion.swift",
    "Packages/KeyboardModules/Sources/KeyboardStore/NativeHebrewEngines.swift",
    "Packages/KeyboardModules/Sources/KeyboardStore/LanguageFiles.swift",
    "Packages/KeyboardModules/Vendor/NivKenLM/NivKenLM.cpp",
    "Packages/KeyboardModules/Vendor/NivKenLM/include/NivKenLM.h",
]

def sha(path):
    digest = hashlib.sha256()
    with path.open("rb") as source:
        for chunk in iter(lambda: source.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, default=ROOT / "build/cold-context-development")
    args = parser.parse_args()
    out = args.out.resolve()
    out.mkdir(parents=True, exist_ok=False)
    package = out / "package"
    package.mkdir()
    results = out / "results"
    results.mkdir()
    manifest = {
        "kind": "development only; original native engines and synthetic inputs",
        "source": subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip(),
        "git_status": subprocess.check_output(["git", "status", "--porcelain"], cwd=ROOT, text=True),
        "tracked_diff_sha256": hashlib.sha256(subprocess.check_output(["git", "diff", "HEAD"], cwd=ROOT)).hexdigest(),
        "product_sha256": {path: sha(ROOT / path) for path in PRODUCT},
        "native_tests_sha256": sha(HERE / "native-tests.swift"),
        "started": datetime.datetime.now(datetime.timezone.utc).isoformat(),
        "commands": [],
    }
    def save():
        (results / "manifest.json").write_text(json.dumps(manifest, indent=2))
    def run(command, name, limit=500):
        before = time.monotonic()
        record = {"command": command, "log": name}
        manifest["commands"].append(record)
        save()
        with (results / name).open("w") as log:
            try:
                completed = subprocess.run(
                    command, cwd=package, env=env, stdout=log,
                    stderr=subprocess.STDOUT, timeout=limit)
                record["exit_code"] = completed.returncode
            except subprocess.TimeoutExpired:
                record["timed_out"] = True
                record["seconds"] = time.monotonic() - before
                save()
                raise
        record["seconds"] = time.monotonic() - before
        save()
        if completed.returncode:
            raise RuntimeError("Command failed; preserved log: " + str(results / name))

    tracked = subprocess.check_output(["git", "ls-files"], cwd=ROOT, text=True).splitlines()
    for name in sorted({Path(path).parts[0] for path in tracked}):
        # Existing Core tests resolve fixture paths relative to their package.
        destination = out / name
        if not destination.exists():
            destination.symlink_to(ROOT / name, target_is_directory=(ROOT / name).is_dir())
    (package / "Sources").mkdir()
    (package / "Sources/KeyboardCore").symlink_to(
        ROOT / "Packages/KeyboardModules/Sources/KeyboardCore", target_is_directory=True)
    (package / "Vendor").symlink_to(ROOT / "Packages/KeyboardModules/Vendor", target_is_directory=True)
    (package / "Tests").symlink_to(ROOT / "Packages/KeyboardModules/Tests", target_is_directory=True)
    adapter = package / "Sources/NivNativeAdapter"
    adapter.mkdir()
    shutil.copy2(ROOT / "Packages/KeyboardModules/Sources/KeyboardStore/NativeHebrewEngines.swift",
                 adapter / "NativeHebrewEngines.swift")
    executable = package / "Sources/ContextDevelopment"
    executable.mkdir()
    shutil.copy2(HERE.parent / "context-development/main.swift", executable / "main.swift")
    tests = package / "NativeContextTests"
    tests.mkdir()
    shutil.copy2(HERE / "native-tests.swift", tests / "NativeTests.swift")
    previous = ast.parse((HERE.parent / "context-development/run.py").read_text())
    recipe = next(ast.literal_eval(node.value) for node in previous.body
                  if isinstance(node, ast.Assign)
                  and any(isinstance(target, ast.Name) and target.id == "PACKAGE" for target in node.targets))
    recipe = recipe.replace(
        '.testTarget(name: "KeyboardCoreTests", dependencies: ["KeyboardCore"])',
        '.testTarget(name: "KeyboardCoreTests", dependencies: ["KeyboardCore"], sources: '
        + json.dumps(FOCUSED) + '),\n'
        + '    .testTarget(name: "NativeContextTests", dependencies: ["KeyboardCore", "NivNativeAdapter"], path: "NativeContextTests")')
    (package / "Package.swift").write_text(recipe)
    resources = ROOT / "Packages/KeyboardModules/Sources/KeyboardStore/Resources/Languages"
    env = dict(os.environ, NIV_LANGUAGE_RESOURCES=str(resources))
    manifest["tools"] = subprocess.check_output(["swift", "--version"], env=env, text=True)
    manifest["resources_sha256"] = {
        path.name: sha(path) for path in resources.iterdir() if path.is_file()
    }
    samples = []
    manifest["fixtures_sha256"] = {}
    for name in ["modern", "mixed", "torah"]:
        fixture = HERE.parent / (
            "qa-quicktype-comparison/Continuous/fixtures/development/"
            "continuous-development-" + name + "-v1.json")
        manifest["fixtures_sha256"][fixture.name] = sha(fixture)
        words = json.loads(fixture.read_text())["expectedText"].split()
        for index, target in enumerate(words):
            if all("\u05d0" <= letter <= "\u05ea" or letter in "\u05f3\u05f4" for letter in target):
                samples.append({
                    "domain": "torah" if name == "torah" else "modern",
                    "context": " ".join(words[:index]) + (" " if index else ""),
                    "target": target,
                })
    learning = HERE.parent / "context-development/learning-development.json"
    manifest["fixtures_sha256"][learning.name] = sha(learning)
    samples += json.loads(learning.read_text())
    inputs = results / "development.json"
    inputs.write_text(json.dumps(samples, ensure_ascii=False))
    manifest["input_sha256"] = sha(inputs)
    save()
    run(["swift", "test", "-c", "release", "-Xswiftc", "-enable-testing",
         "--jobs", "2", "--filter", FILTER], "tests.log")
    run(["swift", "build", "-c", "release", "-Xswiftc", "-enable-testing",
         "--jobs", "2", "--product", "ContextDevelopment"], "build.log")
    binary = package / ".build/release/ContextDevelopment"
    manifest["binary_sha256"] = sha(binary)
    run([str(binary), str(resources), str(inputs)], "development-result.json", limit=150)
    manifest["finished"] = datetime.datetime.now(datetime.timezone.utc).isoformat()
    save()
    print(json.dumps({"manifest": str(results / "manifest.json"),
                      "development_result": str(results / "development-result.json")}, indent=2))

if __name__ == "__main__":
    main()
