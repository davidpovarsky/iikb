#!/usr/bin/env python3
"""Prepare pinned host packages; run only by the coordinated benchmark owner."""
import argparse
import hashlib
import json
import math
import os
from pathlib import Path
import platform
import signal
import subprocess
import sys
import time

BASELINE = "b8c8b985ebc6337c0f2cd4a51798f8535be1669a"
CANDIDATE = "7446ce3bf78e26c2cf71cd4fb15cca841f717785"
FROZEN_SHA256 = "ee2465a0d22e6505524f7fe3b43163fb6695752ac6eb864f3d765661da9eeef1"
CONFIGURATION = "cal-2.0"
MODULE = "Packages/KeyboardModules/"
RESOURCE_PREFIX = MODULE + "Sources/KeyboardStore/Resources/Languages/"
SAMPLE_PATH = "scripts/hanlin-hebrew/unified-fusion/calibration-fresh-fixed.json"
BENCH_PATH = "scripts/hanlin-hebrew/unified-fusion/benchmark_fusion.swift"
ADAPTER_PATH = MODULE + "Sources/KeyboardStore/NativeHebrewEngines.swift"
PACKAGE_PATH = MODULE + "Package.swift"
SOURCE_ROOTS = {
    MODULE + "Sources/KeyboardCore/": "Sources/KeyboardCore/",
    MODULE + "Vendor/NivKenLM/": "Vendor/NivKenLM/",
    MODULE + "Vendor/NivSymSpellSwift/": "Vendor/NivSymSpellSwift/",
}
SOURCE_FILES = {
    ADAPTER_PATH: "Sources/NivNativeAdapter/NativeHebrewEngines.swift",
    BENCH_PATH: "Sources/FusionBenchmark/main.swift",
    PACKAGE_PATH: "provenance/OriginalPackage.swift",
}
RESOURCES = [
    "he-modern.klm", "he-sacred.klm", "he-modern-kenlm.contexts",
    "he-sacred-kenlm.contexts", "he-symspell.nss", "he-mixed-expanded.lexicon",
    "he-modern-expanded.lexicon", "he-sacred-expanded.lexicon", "he-dicta-valid.words",
    "he-network-v3.network", "he-context-v3.contexts", "he-context-expanded.contexts",
    "he.contexts", "he-context.txt",
]
PACKAGE = '''// swift-tools-version: 6.2
import PackageDescription

let shipped: [SwiftSetting] = [.treatAllWarnings(as: .error)]
let onMain: [SwiftSetting] = shipped + [.defaultIsolation(MainActor.self)]

let package = Package(
    name: "NivFusionHostBench",
    platforms: [.macOS(.v26)],
    targets: [
        .target(name: "KeyboardCore", exclude: ["AGENTS.md"], swiftSettings: shipped),
        .target(
            name: "NivKenLM", path: "Vendor/NivKenLM",
            exclude: [
                "LICENSE", "COPYING", "COPYING.3", "COPYING.LESSER.3",
                "LICENSE-double-conversion", "UPSTREAM.json", "src/util/usage.cc",
            ],
            sources: ["NivKenLM.cpp", "src"], publicHeadersPath: "include",
            cxxSettings: [
                .define("KENLM_MAX_ORDER", to: "6"),
                .define("_LIBCPP_ENABLE_CXX17_REMOVED_UNARY_BINARY_FUNCTION"),
                .headerSearchPath("src"),
            ]),
        .target(
            name: "NivSymSpellSwift", path: "Vendor/NivSymSpellSwift",
            exclude: ["LICENSE", "UPSTREAM.json"],
            swiftSettings: [.swiftLanguageMode(.v5)]),
        .target(
            name: "NivNativeAdapter",
            dependencies: ["KeyboardCore", "NivKenLM", "NivSymSpellSwift"],
            swiftSettings: onMain),
        .executableTarget(
            name: "FusionBenchmark", dependencies: ["KeyboardCore", "NivNativeAdapter"]),
    ],
    cxxLanguageStandard: .cxx17
)
'''


def fail(message):
    raise RuntimeError(message)


def git(repo, *args):
    result = subprocess.run(["git", "-C", str(repo)] + list(args),
                            stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=30)
    if result.returncode:
        fail("git read failed (exit %s): %s" % (result.returncode, " ".join(args)))
    return result.stdout


def check_checkout(repo, expected):
    if git(repo, "rev-parse", "HEAD").decode().strip() != expected:
        fail("checkout HEAD does not equal required commit: " + expected)
    result = subprocess.run(
        ["git", "-C", str(repo), "config", "--get-regexp",
         r"^(extensions\.partialclone|remote\..*\.promisor)$"],
        stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=10)
    if result.returncode not in (0, 1):
        fail("cannot inspect partial-clone configuration")
    for line in result.stdout.decode().splitlines():
        key, value = line.split(None, 1)
        if key.lower() == "extensions.partialclone" or value.lower() in ("true", "1", "yes", "on"):
            fail("partial/promisor checkout is unsupported; this recipe never fetches")


def tree(repo, sha, paths):
    entries = {}
    raw = git(repo, "ls-tree", "-r", "-z", "--full-tree", sha, "--", *paths)
    for item in raw.split(b"\0"):
        if not item:
            continue
        meta, name = item.split(b"\t", 1)
        mode, kind, oid = meta.decode().split()
        path = name.decode("utf-8")
        if kind != "blob" or mode not in ("100644", "100755"):
            fail("unsupported source entry (no symlink/submodule expansion): " + path)
        entries[path] = {"mode": mode, "git_blob": oid}
    return entries


def fingerprint(path):
    size = path.stat().st_size
    digest = hashlib.sha256()
    blob = hashlib.sha1(("blob %d\0" % size).encode())
    consumed = 0
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
            blob.update(chunk)
            consumed += len(chunk)
    if consumed != size:
        fail("input changed while hashing: " + str(path))
    return {"bytes": size, "sha256": digest.hexdigest(), "git_blob": blob.hexdigest()}


def write_json(path, value):
    with path.open("x", encoding="utf-8") as handle:
        json.dump(value, handle, ensure_ascii=False, indent=2, sort_keys=True)
        handle.write("\n")


def export_sources(repo, entries, destination):
    # cat-file reads exact commit blobs, not possibly modified working files.
    process = subprocess.Popen(["git", "-C", str(repo), "cat-file", "--batch"],
                               stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                               stderr=subprocess.DEVNULL)
    recorded = {}
    try:
        for source, entry in sorted(entries.items()):
            target = SOURCE_FILES.get(source)
            if target is None:
                for prefix, mapped in SOURCE_ROOTS.items():
                    if source.startswith(prefix):
                        target = mapped + source[len(prefix):]
                        break
            if target is None or Path(target).is_absolute() or ".." in Path(target).parts:
                fail("unexpected source mapping: " + source)
            process.stdin.write((entry["git_blob"] + "\n").encode())
            process.stdin.flush()
            header = process.stdout.readline().decode().strip().split()
            if len(header) != 3 or header[:2] != [entry["git_blob"], "blob"]:
                fail("required source blob is not available locally")
            size = int(header[2])
            data = process.stdout.read(size)
            if len(data) != size or process.stdout.read(1) != b"\n":
                fail("incomplete git blob stream")
            actual = hashlib.sha1(("blob %d\0" % size).encode() + data).hexdigest()
            if actual != entry["git_blob"]:
                fail("source blob identity mismatch: " + source)
            path = destination / target
            path.parent.mkdir(parents=True, exist_ok=True)
            with path.open("xb") as handle:
                handle.write(data)
            path.chmod(0o755 if entry["mode"] == "100755" else 0o644)
            recorded[target] = dict(entry, source=source, bytes=size,
                                    sha256=hashlib.sha256(data).hexdigest())
        process.stdin.close()
        if process.wait(timeout=10):
            fail("git cat-file did not finish successfully")
    finally:
        if process.poll() is None:
            process.terminate()
            process.wait(timeout=10)
    package_path = destination / "Package.swift"
    with package_path.open("x", encoding="utf-8") as handle:
        handle.write(PACKAGE)
    recorded["Package.swift"] = fingerprint(package_path)
    return recorded


def prepare(args):
    baseline = Path(args.baseline_checkout).resolve(strict=True)
    candidate = Path(args.candidate_checkout).resolve(strict=True)
    resources = Path(args.resources).resolve(strict=True)
    samples = Path(args.samples).resolve(strict=True)
    out = Path(args.output).absolute()
    if out.exists() or not out.parent.is_dir():
        fail("output must be a new directory under an existing parent")
    for repo, sha in ((baseline, BASELINE), (candidate, CANDIDATE)):
        check_checkout(repo, sha)
    paths = [p.rstrip("/") for p in SOURCE_ROOTS] + list(SOURCE_FILES)
    first = tree(baseline, BASELINE, paths)
    second = tree(candidate, CANDIDATE, paths)
    for required in SOURCE_FILES:
        if required not in first or required not in second:
            fail("missing required source file: " + required)
    for prefix in SOURCE_ROOTS:
        if not any(p.startswith(prefix) for p in first) or not any(p.startswith(prefix) for p in second):
            fail("missing required source directory: " + prefix)
    fixed_first = {p: v for p, v in first.items() if not p.startswith(MODULE + "Sources/KeyboardCore/")}
    fixed_second = {p: v for p, v in second.items() if not p.startswith(MODULE + "Sources/KeyboardCore/")}
    if fixed_first != fixed_second:
        fail("native sources, adapter, benchmark, or original package changed; review recipe first")
    input_paths = [RESOURCE_PREFIX + p for p in RESOURCES] + [SAMPLE_PATH]
    expected = tree(baseline, BASELINE, input_paths)
    if expected != tree(candidate, CANDIDATE, input_paths) or len(expected) != len(input_paths):
        fail("baseline/candidate resource or frozen-input blobs do not match")
    inputs = {}
    for name in RESOURCES:
        value = fingerprint(resources / name)
        if value["git_blob"] != expected[RESOURCE_PREFIX + name]["git_blob"]:
            fail("resource bytes do not match B27: " + name)
        inputs[name] = value
    frozen = fingerprint(samples)  # Hash bytes only; never parse or display samples.
    if frozen["sha256"] != FROZEN_SHA256 or frozen["git_blob"] != expected[SAMPLE_PATH]["git_blob"]:
        fail("frozen sample identity mismatch")
    out.mkdir(mode=0o700)
    manifests = {}
    for label, repo, sha, entries in (("baseline", baseline, BASELINE, first),
                                       ("candidate", candidate, CANDIDATE, second)):
        dest = out / label
        dest.mkdir()
        manifests[label] = {"commit": sha, "checkout": str(repo),
                            "files": export_sources(repo, entries, dest)}
    manifest = {"schema": 1, "status": "prepared_not_built_not_measured",
                "configuration": CONFIGURATION, "resources": str(resources),
                "samples": str(samples), "resource_files": inputs, "frozen": frozen,
                "source": manifests, "recipe_sha256": fingerprint(Path(__file__))["sha256"],
                "created_unix": int(time.time())}
    write_json(out / "manifest.json", manifest)
    print(json.dumps({"status": manifest["status"], "manifest": str(out / "manifest.json")}))


def verify_inputs(manifest):
    for name, expected in manifest["resource_files"].items():
        if fingerprint(Path(manifest["resources"]) / name) != expected:
            fail("shared resource changed: " + name)
    if fingerprint(Path(manifest["samples"])) != manifest["frozen"]:
        fail("frozen input changed")


def verify_prepared_sources(out, manifest):
    for label, details in manifest["source"].items():
        root = out / label
        actual_files = set()
        for path in root.rglob("*"):
            relative = path.relative_to(root)
            if relative.parts[0] in (".build", ".swiftpm"):
                continue
            if path.is_symlink():
                fail("unexpected symlink in prepared source: " + str(relative))
            if path.is_file():
                actual_files.add(relative.as_posix())
        if actual_files != set(details["files"]):
            fail("prepared source inventory changed: " + label)
        for name, expected in details["files"].items():
            actual = fingerprint(root / name)
            if actual["sha256"] != expected["sha256"] or actual["bytes"] != expected["bytes"]:
                fail("prepared source changed: " + label + "/" + name)


def invoke_owned(command, work, env, timeout, log=None):
    # A timeout stops only this invocation's newly created process group.
    process = subprocess.Popen(command, cwd=work, env=env, stdin=subprocess.DEVNULL,
                               stdout=log if log is not None else subprocess.PIPE,
                               stderr=subprocess.STDOUT if log is not None else subprocess.PIPE,
                               start_new_session=True)
    timed_out = False
    try:
        output, error = process.communicate(timeout=timeout)
    except subprocess.TimeoutExpired:
        timed_out = True
        try:
            os.killpg(process.pid, signal.SIGTERM)
        except ProcessLookupError:
            pass
        try:
            output, error = process.communicate(timeout=10)
        except subprocess.TimeoutExpired:
            try:
                os.killpg(process.pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
            output, error = process.communicate(timeout=10)
    return {"returncode": process.returncode, "timed_out": timed_out,
            "stdout": output or b"", "stderr": error or b""}


COUNTERS = {"literal_errors", "typo_pool_total", "typo_pool_hit", "typo_pool_symspell_touch",
            "typo_total", "typo_bar", "typo_symspell_top16", "typo_auto", "valid_auto_changes",
            "coverage", "next_total", "next1", "next3"}
ARRAYS = {"bar_prefix2", "prefix1", "prefix2", "prefix_total"}
TIMINGS = {"bar_p95_ms", "spelling_p95_ms", "prefix_p95_ms"}
LABELS = {"configuration", "domain", "mode"}
ROW_KEYS = COUNTERS | ARRAYS | TIMINGS | LABELS
EXPECTED_ROWS = {("modern", "modern"), ("modern", "mixed"), ("torah", "sacred"), ("torah", "mixed")}


def parse_aggregates(output):
    rows = {}
    loaded = False
    for line in output.decode("utf-8").splitlines():
        if line.startswith("LOADED "):
            fields = line.split()
            if loaded or len(fields) != 5 or fields[1:3] != ["5", "5"] or not all(x.isdigit() for x in fields[3:]):
                fail("invalid native-load metadata")
            loaded = True
            continue
        if line.startswith("SMOKE "):
            continue  # Fixed source smoke output is not persisted.
        if not line.strip():
            continue
        if not line.startswith("{"):
            fail("unexpected benchmark output; raw line withheld")
        row = json.loads(line)
        if not isinstance(row, dict) or set(row) != ROW_KEYS:
            fail("unexpected aggregate schema")
        if row["configuration"] != CONFIGURATION:
            fail("wrong benchmark policy")
        key = (row["domain"], row["mode"])
        if key not in EXPECTED_ROWS or key in rows:
            fail("unexpected or duplicated domain/mode row")
        if any(type(row[k]) is not int or row[k] < 0 for k in COUNTERS):
            fail("invalid aggregate count")
        if any(not isinstance(row[k], list) or len(row[k]) != 3
               or any(type(v) is not int or v < 0 for v in row[k]) for k in ARRAYS):
            fail("invalid prefix counters")
        if any(type(row[k]) not in (int, float) or not math.isfinite(row[k]) or row[k] < 0 for k in TIMINGS):
            fail("invalid aggregate timing")
        if row["next_total"] != 60 or not all(row["prefix_total"]) or row["typo_total"] == 0:
            fail("incomplete frozen120 denominator (expected 60 targets per domain/mode)")
        if not (row["next1"] <= row["next3"] <= row["next_total"]
                and row["coverage"] <= row["next_total"]
                and row["typo_total"] <= row["next_total"]
                and row["valid_auto_changes"] <= row["next_total"]
                and row["typo_pool_symspell_touch"] <= row["typo_pool_hit"]
                <= row["typo_pool_total"] <= row["typo_total"]
                and row["literal_errors"] <= sum(row["prefix_total"])):
            fail("inconsistent aggregate counter bounds")
        if any(row[k] > row["typo_total"] for k in ("typo_bar", "typo_auto", "typo_symspell_top16")):
            fail("typo hits exceed measured denominator")
        for index in range(3):
            total = row["prefix_total"][index]
            if not (row["prefix1"][index] <= row["prefix2"][index] <= total <= row["next_total"]
                    and row["bar_prefix2"][index] <= total):
                fail("prefix hits exceed measured denominator")
        rows[key] = row
    if not loaded or set(rows) != EXPECTED_ROWS:
        fail("incomplete benchmark output")
    return rows


def run_pair(args):
    if platform.system() != "Darwin" or int(platform.mac_ver()[0].split(".")[0]) < 26:
        fail("this host recipe requires macOS 26 or later")
    out = Path(args.prepared).resolve(strict=True)
    manifest = json.loads((out / "manifest.json").read_text())
    if manifest.get("schema") != 1 or manifest.get("status") != "prepared_not_built_not_measured":
        fail("unexpected preparation manifest")
    if (manifest.get("configuration") != CONFIGURATION
            or manifest["frozen"]["sha256"] != FROZEN_SHA256
            or set(manifest["resource_files"]) != set(RESOURCES)
            or set(manifest["source"]) != {"baseline", "candidate"}):
        fail("unexpected input or source contract")
    if manifest["recipe_sha256"] != fingerprint(Path(__file__))["sha256"]:
        fail("recipe changed since preparation")
    if manifest["source"]["baseline"]["commit"] != BASELINE or manifest["source"]["candidate"]["commit"] != CANDIDATE:
        fail("unexpected source pins")
    results = out / "results"
    if results.exists():
        fail("results already exist; do not overwrite evidence")
    swift = Path(args.swift).resolve(strict=True)
    if not swift.is_file() or not os.access(swift, os.X_OK):
        fail("explicit swift executable is not executable")
    verify_inputs(manifest)
    verify_prepared_sources(out, manifest)
    results.mkdir(mode=0o700)
    env = os.environ.copy()
    for key in ("SWIFT_EXEC", "SWIFT_DRIVER_SWIFT_FRONTEND_EXEC", "SWIFTPM_BUILD_DIR"):
        if env.get(key):
            fail("remove compiler/build override before paired measurement: " + key)
    version = subprocess.run([str(swift), "--version"], stdout=subprocess.PIPE,
                             stderr=subprocess.PIPE, timeout=30, env=env)
    if version.returncode:
        fail("cannot identify selected toolchain")
    write_json(results / "toolchain.json", {"swift": str(swift), "version": version.stdout.decode().strip(),
                                           "macOS": platform.mac_ver()[0], "machine": platform.machine(),
                                           "jobs": args.jobs, "order": ["baseline", "candidate"]})
    binaries = {}
    # Complete both sequential builds before starting either measured replay.
    for label in ("baseline", "candidate"):
        work = out / label
        verify_prepared_sources(out, manifest)
        command = [str(swift), "build", "-c", "release", "-Xswiftc", "-enable-testing", "--jobs", str(args.jobs)]
        started = time.monotonic()
        with (results / (label + ".build.log")).open("xb") as log:
            built = invoke_owned(command, work, env, args.build_timeout, log)
        write_json(results / (label + ".build.json"), {"command": command, "cwd": str(work),
                    "returncode": built["returncode"], "timed_out": built["timed_out"],
                    "phase": "build", "side": label, "seconds": time.monotonic() - started})
        if built["returncode"] or built["timed_out"]:
            fail(label + " build failed or timed out; no quality result")
        location = subprocess.run([str(swift), "build", "-c", "release", "--show-bin-path"],
                                  cwd=work, env=env, stdout=subprocess.PIPE,
                                  stderr=subprocess.PIPE, timeout=30)
        if location.returncode:
            fail("cannot obtain the selected toolchain's release output path")
        directory = Path(location.stdout.decode().strip())
        if not directory.is_absolute():
            directory = work / directory
        binary = (directory / "FusionBenchmark").resolve()
        if not binary.is_relative_to(work.resolve()):
            fail("unexpected build output outside the isolated package")
        if not binary.is_file() or not os.access(binary, os.X_OK):
            fail("expected release executable missing; no fallback executable used")
        binaries[label] = binary
    verify_prepared_sources(out, manifest)
    measured = {}
    for label in ("baseline", "candidate"):
        work = out / label
        binary = binaries[label]
        verify_prepared_sources(out, manifest)
        verify_inputs(manifest)
        started = time.monotonic()
        result = invoke_owned([str(binary), manifest["resources"], manifest["samples"], CONFIGURATION],
                              work, env, args.benchmark_timeout)
        write_json(results / (label + ".execution.json"), {
            "returncode": result["returncode"], "timed_out": result["timed_out"],
            "phase": "benchmark", "side": label, "seconds": time.monotonic() - started,
            "binary": fingerprint(binary), "stdout_bytes": len(result["stdout"]),
            "stdout_sha256": hashlib.sha256(result["stdout"]).hexdigest(),
            "stderr_bytes": len(result["stderr"]), "stderr_sha256": hashlib.sha256(result["stderr"]).hexdigest()})
        if result["returncode"] or result["timed_out"]:
            fail(label + " benchmark failed or timed out; raw benchmark output withheld")
        measured[label] = parse_aggregates(result["stdout"])
        write_json(results / (label + ".aggregates.json"), [measured[label][k] for k in sorted(EXPECTED_ROWS)])
    verify_inputs(manifest)
    verify_prepared_sources(out, manifest)
    differences = []
    safety = []
    timings = []
    for key in sorted(EXPECTED_ROWS):
        a, b = measured["baseline"][key], measured["candidate"][key]
        for field in sorted(ROW_KEYS - TIMINGS):
            if a[field] != b[field]:
                differences.append({"domain": key[0], "mode": key[1], "field": field,
                                    "baseline": a[field], "candidate": b[field]})
        for label, row in (("baseline", a), ("candidate", b)):
            if row["literal_errors"] or row["valid_auto_changes"]:
                safety.append({"side": label, "domain": key[0], "mode": key[1],
                               "literal_errors": row["literal_errors"], "valid_auto_changes": row["valid_auto_changes"]})
        timings.append({"domain": key[0], "mode": key[1],
                        "baseline": {k: a[k] for k in sorted(TIMINGS)},
                        "candidate": {k: b[k] for k in sorted(TIMINGS)}})
    passed = not differences and not safety
    report = {"status": "paired_aggregate_equal" if passed else "review_required",
              "baseline": BASELINE, "candidate": CANDIDATE, "configuration": CONFIGURATION,
              "rows_per_side": 4, "fresh_sha256": FROZEN_SHA256,
              "count_differences": differences, "protected_word_errors": safety,
              "host_timings_not_a_gate": timings,
              "scope": "frozen fresh120 host fusion only; no UIKit/LatinIME/device/Core-test acceptance"}
    write_json(results / "comparison.json", report)
    print(json.dumps({"status": report["status"], "report": str(results / "comparison.json")}))
    return 0 if passed else 2


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="action", required=True)
    prep = sub.add_parser("prepare", help="create source packages only; never invokes Swift")
    prep.add_argument("--baseline-checkout", required=True)
    prep.add_argument("--candidate-checkout", required=True)
    prep.add_argument("--resources", required=True)
    prep.add_argument("--samples", required=True)
    prep.add_argument("--output", required=True)
    run = sub.add_parser("run", help="owner-only one-shot build and paired measurement after resource coordination")
    run.add_argument("--prepared", required=True)
    run.add_argument("--swift", required=True)
    run.add_argument("--jobs", type=int, choices=[1, 2], default=1)
    run.add_argument("--build-timeout", type=int, default=1800)
    run.add_argument("--benchmark-timeout", type=int, default=600)
    args = parser.parse_args()
    try:
        if args.action == "prepare":
            prepare(args)
            return 0
        if args.build_timeout <= 0 or args.benchmark_timeout <= 0:
            fail("timeouts must be positive")
        return run_pair(args)
    except Exception as error:
        # Do not print decoded sample content or untrusted subprocess output.
        if isinstance(error, RuntimeError):
            message = str(error)
        else:
            message = type(error).__name__ + "; raw exception detail withheld"
        print(json.dumps({"status": "incomplete_no_quality_pass", "error": message}), file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
