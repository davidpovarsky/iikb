#!/usr/bin/env python3
"""Run the recovered, pinned host comparison on one isolated GitHub Mac."""

import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys

BASELINE = "b8c8b985ebc6337c0f2cd4a51798f8535be1669a"
CANDIDATE = "bde9a500b3da3ba18530efc487432e5fc36d7f36"
RECIPE_SHA = "8d278e051ff21dd3b1e840cb7f104c45f3f90b16823809b967b910905095ec69"
ORIGINAL_RECIPE_SHA = "0726eb10a109f28032f715a539264ba7887cf593ca3cf65f1329a765819f9fef"
GIB = 1024**3


def command(arguments, **kwargs):
    return subprocess.run(arguments, check=True, text=True, **kwargs)


def captured(arguments):
    return command(arguments, capture_output=True, timeout=30).stdout.strip()


def main():
    if os.environ.get("GITHUB_ACTIONS") != "true":
        raise RuntimeError("This entry point requires its isolated GitHub runner.")
    if os.environ.get("GITHUB_REPOSITORY") != "davidpovarsky/iikb":
        raise RuntimeError("Unexpected repository.")
    event = json.loads(Path(os.environ["GITHUB_EVENT_PATH"]).read_text())
    if event.get("repository", {}).get("private") is not False:
        raise RuntimeError("Only the existing public repository is eligible.")
    recipe = Path(__file__).with_name("paired_fusion_bde9a500.py")
    if hashlib.sha256(recipe.read_bytes()).hexdigest() != RECIPE_SHA:
        raise RuntimeError("Reviewed driver-path recipe changed.")
    original = recipe.with_name("paired_fusion_original.py")
    if hashlib.sha256(original.read_bytes()).hexdigest() != ORIGINAL_RECIPE_SHA:
        raise RuntimeError("Recovered original recipe changed.")

    repository = Path(captured(["git", "rev-parse", "--show-toplevel"]))
    temporary = Path(os.environ["RUNNER_TEMP"])
    root = temporary / ("niv-host-pair-" + os.environ["GITHUB_RUN_ID"])
    if root.exists():
        raise RuntimeError("Output already exists; preserve the original attempt.")
    developer = Path("/Applications/Xcode_27.2.app/Contents/Developer")
    swift = developer / "Toolchains/XcodeDefault.xctoolchain/usr/bin/swift"
    if not swift.is_file():
        raise RuntimeError("The required Xcode 27.2 toolchain is absent.")
    os.environ["DEVELOPER_DIR"] = str(developer)
    xcode_version = captured(["/usr/bin/xcodebuild", "-version"])
    if xcode_version.splitlines()[0] != "Xcode 27.2":
        raise RuntimeError("The required Xcode 27.2 version was not verified.")

    memory_text = captured(["/usr/bin/memory_pressure", "-Q"])
    matched = re.search(r"System-wide memory free percentage:\s*(\d+)%", memory_text)
    if matched is None:
        raise RuntimeError("Cannot read the original memory-availability measure.")
    total_memory = int(captured(["/usr/sbin/sysctl", "-n", "hw.memsize"]))
    available_memory = total_memory * int(matched.group(1)) // 100
    free_disk = shutil.disk_usage(temporary).free
    admission = {
        "free_disk_bytes": free_disk,
        "available_memory_bytes": available_memory,
        "memory_measurement": memory_text,
        "required_disk_bytes": 10 * GIB,
        "required_memory_bytes": 5 * GIB,
        "own_forecast_disk_bytes": 2 * GIB,
        "own_forecast_memory_bytes": 3 * GIB,
        "os_disk_margin_bytes": 8 * GIB,
        "os_memory_margin_bytes": 2 * GIB,
        "xcode": xcode_version,
        "swift": captured([str(swift), "--version"]),
        "source_head": captured(["git", "rev-parse", "HEAD"]),
        "baseline": BASELINE,
        "candidate": CANDIDATE,
        "recipe_sha256": RECIPE_SHA,
        "original_recipe_sha256": ORIGINAL_RECIPE_SHA,
    }
    print("NIV_HOST_ADMISSION " + json.dumps(admission, ensure_ascii=False), flush=True)
    if free_disk < 10 * GIB or available_memory < 5 * GIB:
        raise RuntimeError("Original disk or memory margin is not met.")

    root.mkdir(mode=0o700)
    (root / "admission.json").write_text(json.dumps(admission, indent=2) + "\n")
    for label, sha in (("baseline", BASELINE), ("candidate", CANDIDATE)):
        command(["git", "cat-file", "-e", sha + "^{commit}"], timeout=30)
        command(
            ["git", "worktree", "add", "--detach", "--no-checkout", str(root / label), sha],
            timeout=30,
        )
    prepared = root / "prepared"
    resource = repository / "Packages/KeyboardModules/Sources/KeyboardStore/Resources/Languages"
    samples = repository / "scripts/hanlin-hebrew/unified-fusion/calibration-fresh-fixed.json"
    command(
        [sys.executable, str(recipe), "prepare", "--baseline-checkout", str(root / "baseline"),
         "--candidate-checkout", str(root / "candidate"), "--resources", str(resource),
         "--samples", str(samples), "--output", str(prepared)],
        timeout=120,
    )
    execution = subprocess.run(
        [sys.executable, str(recipe), "run", "--prepared", str(prepared), "--swift", str(swift),
         "--jobs", "1"],
        check=False,
    )
    results = prepared / "results"
    if results.is_dir():
        for name in ("toolchain.json", "baseline.build.json", "candidate.build.json",
                     "baseline.execution.json", "candidate.execution.json",
                     "baseline.aggregates.json", "candidate.aggregates.json", "comparison.json"):
            path = results / name
            if path.is_file():
                content = path.read_bytes()
                print("NIV_HOST_RESULT " + json.dumps({"name": name,
                      "sha256": hashlib.sha256(content).hexdigest(),
                      "result": json.loads(content)}, ensure_ascii=False), flush=True)
        if execution.returncode:
            for name in ("baseline.build.log", "candidate.build.log"):
                path = results / name
                if path.is_file():
                    print("NIV_HOST_BUILD_LOG " + name, flush=True)
                    print(path.read_text(errors="replace")[-24000:], flush=True)
    print("NIV_HOST_EXIT " + str(execution.returncode), flush=True)
    return execution.returncode


if __name__ == "__main__":
    sys.exit(main())
