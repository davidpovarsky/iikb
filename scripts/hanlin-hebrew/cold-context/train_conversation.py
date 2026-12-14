#!/usr/bin/env python3
"""Build a bounded, train-only conversational Hebrew KenLM and proposal index."""
import argparse
import bz2
import datetime
import hashlib
import json
import os
from pathlib import Path
import re
import resource
import shutil
import subprocess
import sys
import time

ROOT = Path(__file__).resolve().parents[3]
TATOEBA_SHA = "acb7b0765d95224551c5692234dfc25de3d5fb87667d118bbf716fd438dd834f"
KNESSET_SHA = "90de0ca905e7988d653052a8bdbd19abd44f301f732ae41ed17d6f791c324b03"
UPSTREAM = "4cb443e60b7bf2c0ddf3c745378f76cb59e254e5"
REMOVE = dict.fromkeys([*range(0x591, 0x5BE), 0x5BF, 0x5C1, 0x5C2, 0x5C4, 0x5C5, 0x5C7])
WORD = re.compile(r"[א-ת]+(?:[׳״'][א-ת]+)*[׳']?")
BOUNDARY = re.compile(r"[.!?׃;\n]+")

def sha(path):
    digest = hashlib.sha256()
    with path.open("rb") as source:
        for chunk in iter(lambda: source.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()

def sequences(line):
    # Identical to build_context_v3.py; its dev/held-out rows are never emitted.
    line = line.translate(REMOVE).replace("’", "׳").replace("‘", "׳")
    line = re.sub(r'(?<=[א-ת])"(?=[א-ת])', "״", line)
    line = re.sub(r"(?<=[א-ת])'(?=[א-ת])", "׳", line)
    for part in BOUNDARY.split(line):
        words = WORD.findall(part)
        if 2 <= len(words) <= 150 and max(map(len, words)) <= 32:
            yield words

def sentence_digest(words):
    return hashlib.blake2b(" ".join(words).encode(), digest_size=12, person=b"niv-context-v3").digest()

def training_partition(digest):
    return int.from_bytes(digest[:4], "little") % 20 not in (0, 1)

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--inputs", required=True, type=Path)
    parser.add_argument("--kenlm-bin", required=True, type=Path)
    parser.add_argument("--dependency-lib", required=True, type=Path)
    parser.add_argument("--out", required=True, type=Path)
    parser.add_argument("--prepare-only", action="store_true")
    args = parser.parse_args()
    out = args.out.resolve()
    out.mkdir(parents=True, exist_ok=False)
    tatoeba = args.inputs / "selected-source/tatoeba-heb-detailed.tsv.bz2"
    compressed = args.inputs / "selected-build/modern-train.txt.zst"
    attribution = args.inputs / "selected-build/he-tatoeba-attribution.txt"
    if sha(tatoeba) != TATOEBA_SHA:
        raise ValueError("Tatoeba source hash differs from the existing corpus lock")
    manifest = {
        "schema": "niv-conversation-kenlm-v1",
        "started": datetime.datetime.now(datetime.timezone.utc).isoformat(),
        "recipe": "Tatoeba training once plus deterministic Knesset training sample with approximately equal token mass; no sentence repetition",
        "recipe_frozen_before_evaluation": True,
        "split": "Existing niv-context-v3 normalized sentence blake2b12; mod20 0 and 1 excluded; duplicates excluded across both inputs",
        "knesset_source": "Existing frozen 1/16 training-only Knesset sample; its prior train/validation split is retained, then the v3 sentence split is also applied",
        "balance": "blake2b8 person niv-conv-v1, unsigned little-endian threshold = 2^64 * Tatoeba-train-tokens / eligible Knesset-train-tokens",
        "source_sha256": {"tatoeba": TATOEBA_SHA, "knesset_training": KNESSET_SHA},
        "upstream": {"repository": "https://github.com/kpu/kenlm", "revision": UPSTREAM},
        "rights": {
            "tatoeba": "Tatoeba sentence contributors; CC BY 2.0 FR; he-tatoeba-attribution.txt is retained",
            "knesset": "Official Knesset transcription via htext-knesset-plenary daf44afc2737942acd57f77ea3299a6bc1b5e2e1; CC0-1.0",
            "kenlm": "LGPL-2.1-or-later and existing component licenses, all existing notices retained",
        },
        "scope": "No private keyboard data, no DictaLM training, no development or held-out sample files opened",
        "commands": [],
    }
    def save():
        (out / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")
    save()
    knesset = out / "verified-knesset-train.txt"
    with knesset.open("xb") as target:
        subprocess.run(["zstd", "-dc", str(compressed)], stdout=target, check=True, timeout=120)
    if sha(knesset) != KNESSET_SHA:
        raise ValueError("Restored Knesset training hash differs from the original native model receipt")
    shutil.copy2(attribution, out / "he-tatoeba-attribution.txt")
    train = out / "conversation-train.txt"
    seen_tatoeba = set()
    stats = {"tatoeba_rows": 0, "tatoeba_tokens": 0, "tatoeba_excluded_partitions": 0,
             "knesset_eligible_rows": 0, "knesset_eligible_tokens": 0,
             "knesset_sampled_rows": 0, "knesset_sampled_tokens": 0}
    with train.open("x", encoding="utf8") as target, bz2.open(tatoeba, "rt", encoding="utf8") as source:
        for line in source:
            columns = line.rstrip("\n").split("\t")
            if len(columns) < 3 or columns[1] != "heb":
                continue
            for words in sequences(columns[2]):
                digest = sentence_digest(words)
                if digest in seen_tatoeba:
                    continue
                seen_tatoeba.add(digest)
                if not training_partition(digest):
                    stats["tatoeba_excluded_partitions"] += 1
                    continue
                target.write(" ".join(words) + "\n")
                stats["tatoeba_rows"] += 1
                stats["tatoeba_tokens"] += len(words)
    # This is a provenance check against the original frozen corpus, not an adjustable gate.
    if (stats["tatoeba_rows"], stats["tatoeba_tokens"]) != (191134, 956593):
        raise ValueError("Original Tatoeba training split was not reproduced exactly")
    def knesset_rows():
        seen = set(seen_tatoeba)
        with knesset.open(encoding="utf8") as source:
            for line in source:
                for words in sequences(line):
                    digest = sentence_digest(words)
                    if digest in seen:
                        continue
                    seen.add(digest)
                    if training_partition(digest):
                        yield words
    for words in knesset_rows():
        stats["knesset_eligible_rows"] += 1
        stats["knesset_eligible_tokens"] += len(words)
    threshold = min(1 << 64, (1 << 64) * stats["tatoeba_tokens"] // stats["knesset_eligible_tokens"])
    with train.open("a", encoding="utf8") as target:
        for words in knesset_rows():
            text = " ".join(words)
            balance = int.from_bytes(hashlib.blake2b(text.encode(), digest_size=8, person=b"niv-conv-v1").digest(), "little")
            if balance >= threshold:
                continue
            target.write(text + "\n")
            stats["knesset_sampled_rows"] += 1
            stats["knesset_sampled_tokens"] += len(words)
    manifest["training"] = stats
    manifest["training_sha256"] = sha(train)
    manifest["training_bytes"] = train.stat().st_size
    manifest["balance_threshold"] = threshold
    manifest["preparation_peak_rss_kib"] = resource.getrusage(resource.RUSAGE_SELF).ru_maxrss
    manifest["training_script_sha256"] = sha(Path(__file__))
    save()
    print(json.dumps({"phase": "prepared", "training": stats, "bytes": train.stat().st_size, "sha256": sha(train)}), flush=True)
    if args.prepare_only:
        return
    env = dict(os.environ)
    env["LD_LIBRARY_PATH"] = str(args.dependency_lib.resolve())
    binaries = {name: args.kenlm_bin.resolve() / name for name in ["lmplz", "build_binary"]}
    manifest["tool_sha256"] = {name: sha(path) for name, path in binaries.items()}
    temporary = out / "sort"
    temporary.mkdir()
    arpa = out / "conversation.arpa"
    model = out / "he-conversation.klm"
    index = out / "he-conversation-kenlm.contexts"
    def limited():
        resource.setrlimit(resource.RLIMIT_AS, (2 * 1024**3, 2 * 1024**3))
        resource.setrlimit(resource.RLIMIT_FSIZE, (256 * 1024**2, 256 * 1024**2))
    def run(command, label, source=None, output=None, memory_limit=True):
        record = {"command": command, "label": label}
        manifest["commands"].append(record)
        save()
        before = time.monotonic()
        with (out / (label + ".log")).open("w") as log:
            timed = ["nice", "-n", "10"] + command
            result = subprocess.run(timed, stdin=source, stdout=output or log, stderr=log,
                                    env=env, timeout=300, preexec_fn=limited if memory_limit else None)
        record.update(
            exit_code=result.returncode, seconds=time.monotonic() - before,
            cumulative_child_peak_rss_kib=resource.getrusage(resource.RUSAGE_CHILDREN).ru_maxrss,
            rss_scope="maximum child process peak so far in this training run; not iOS memory")
        save()
        if result.returncode:
            raise RuntimeError("Build step failed; preserved logs for " + label)
    with train.open("rb") as source, arpa.open("xb") as target:
        run([str(binaries["lmplz"]), "-o", "5", "-S", "768M", "-T", str(temporary),
             "--prune", "0", "1", "2", "3", "4"], "lmplz", source=source, output=target)
    run([str(binaries["build_binary"]), "-q", "8", "-b", "8", "-a", "64", "trie",
         str(arpa), str(model)], "build_binary")
    extractor = ROOT / "scripts/hanlin-hebrew/unified-fusion/build_continuations.py"
    run([sys.executable, str(extractor), str(arpa), str(index)], "continuations")
    manifest["artifacts"] = {p.name: {"bytes": p.stat().st_size, "sha256": sha(p)} for p in [model, index, arpa]}
    manifest["proposal_index"] = json.loads((out / "continuations.log").read_text())
    manifest["finished"] = datetime.datetime.now(datetime.timezone.utc).isoformat()
    save()
    print(json.dumps({"phase": "built", "artifacts": manifest["artifacts"], "proposal_index": manifest["proposal_index"]}), flush=True)

if __name__ == "__main__":
    main()
